import Foundation

/// A **sandboxed `io` library** for the compat shim. The Lua sandbox removes the
/// real `io` (arbitrary filesystem access); this reintroduces the slice
/// MUSHclient plugins actually use — `io.open`/`io.lines` to read a config/data
/// file, `io.write`/`io.flush` (no-ops) — gated by the same path guard as
/// lsqlite3 (`sqliteAllows`), so a plugin can only touch files inside the
/// `~/Documents/Proteles` tree. Backed by two host primitives, `proteles
/// .readFile`/`proteles.writeFile`, with the Lua-side file objects built on top.
public extension LuaRuntime {
    /// `proteles.readFile(path)` → the file's contents (UTF-8, then Latin-1 for
    /// legacy files), or nil if the path is outside the sandbox or unreadable.
    nonisolated func readFileContents(_ path: String) -> String? {
        guard sqliteAllows(path) else { return nil }
        guard let data = FileManager.default.contents(atPath: normalizedPath(path)) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    /// Raw file bytes (no string conversion), sandbox-gated like
    /// ``readFileContents(_:)`` — used to load a miniwindow image (PNG/BMP) from
    /// the plugin's data dir without NUL-truncating the binary.
    nonisolated func readFileData(_ path: String) -> Data? {
        guard sqliteAllows(path) else { return nil }
        return FileManager.default.contents(atPath: normalizedPath(path))
    }

    /// Raw binary write, sandbox-gated like ``writeFileAllowed``. Miniwindow
    /// `WindowWrite` uses this for PNG/BMP output.
    nonisolated func writeFileDataAllowed(_ path: String, _ data: Data) -> Bool {
        guard sqliteAllows(path), !refusesCodeWrite(path) else { return false }
        do {
            try data.write(to: URL(fileURLWithPath: normalizedPath(path)), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// `proteles.writeFile(path, content)` → write atomically, returning success.
    /// nil/false if the path is outside the sandbox.
    nonisolated func writeFileAllowed(_ path: String, _ content: String) -> Bool {
        guard sqliteAllows(path), !refusesCodeWrite(path) else { return false }
        do {
            try content.write(toFile: normalizedPath(path), atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// iOS doesn't let plugins update themselves: the App Store bars an app
    /// from downloading code that changes what it does (D-150).
    internal nonisolated static let blocksPluginUpdatesByDefault: Bool = {
        #if os(iOS)
            true
        #else
            false
        #endif
    }()

    /// Whether writing `path` would replace a plugin's code, where that isn't
    /// allowed: a `.lua` or `.xml` file in the Plugins folder, or a bundled
    /// plugin's own file, which has no path a script can write to. Plugins
    /// keep writing their data, wherever it lives.
    internal nonisolated func refusesCodeWrite(_ path: String) -> Bool {
        guard blocksPluginUpdates else { return false }
        guard !path.isEmpty else { return true }
        let file = URL(fileURLWithPath: normalizedPath(path)).standardizedFileURL
        guard ["lua", "xml"].contains(file.pathExtension.lowercased()) else { return false }
        guard let sqliteDirectory, sqliteAllows(path) else { return true }
        let plugins = URL(fileURLWithPath: sqliteDirectory).standardizedFileURL
            .appendingPathComponent("Plugins").path + "/"
        return file.path.lowercased().hasPrefix(plugins.lowercased())
    }

    /// The Lua `io` library, built over the two host primitives. Installed by
    /// ``loadCompatShim()``.
    internal nonisolated static let ioShimSource = """
    io = {}
    local function __reader(content)
      local pos = 1
      local h = {}
      function h:read(fmt)
        fmt = fmt or "l"
        if type(fmt) == "string" then fmt = fmt:gsub("^%*", "") end
        if pos > #content then return nil end
        if fmt == "a" then local r = content:sub(pos); pos = #content + 1; return r end
        if fmt == "n" then
          local r = content:match("%-?%d+%.?%d*", pos)
          if r then pos = pos + #r end
          return tonumber(r)
        end
        local nl = content:find("\\n", pos, true)
        local line
        if nl then line = content:sub(pos, nl - 1); pos = nl + 1
        else line = content:sub(pos); pos = #content + 1 end
        -- Strip a trailing CR so a CRLF (Windows) file reads like MUSHclient's
        -- text-mode io.lines: otherwise a config line keeps a stray carriage
        -- return and an exact match (e.g. the Message Gagger gag patterns) never
        -- fires against the CR-less MUD line.
        if line:sub(-1) == "\\r" then line = line:sub(1, -2) end
        if fmt == "L" then return line .. "\\n" end
        return line
      end
      function h:lines() return function() return h:read("l") end end
      function h:write() return h end
      function h:flush() return h end
      function h:close() return true end
      return h
    end
    local function __writer(path, existing)
      local buf = existing and { existing } or {}
      local h = {}
      function h:write(...)
        for _, v in ipairs({...}) do buf[#buf + 1] = tostring(v) end
        return h
      end
      function h:lines() return function() return nil end end
      function h:read() return nil end
      function h:flush() proteles.writeFile(path, table.concat(buf)); return h end
      function h:close() proteles.writeFile(path, table.concat(buf)); return true end
      return h
    end
    function io.open(path, mode)
      mode = mode or "r"
      if mode:find("r") then
        local content = proteles.readFile(path)
        if content == nil then return nil, tostring(path) .. ": No such file or directory" end
        return __reader(content)
      end
      if proteles.refusesCodeWrite(path or "") then
        local reason = "plugins can't update themselves on iPhone and iPad"
        if ColourNote then
          ColourNote("orange", "", "Proteles: " .. reason .. ". Import the new version from Files.")
        end
        return nil, tostring(path) .. ": " .. reason
      end
      local existing = mode:find("a") and proteles.readFile(path) or nil
      return __writer(path, existing)
    end
    function io.lines(path)
      local h, err = io.open(path, "r")
      if not h then error(err or (tostring(path) .. ": cannot open"), 2) end
      return h:lines()
    end
    function io.read() return nil end
    function io.write() return io end
    function io.flush() return io end
    function io.close() return true end

    -- os.execute: we never spawn a shell. The one MUSHclient idiom plugins use
    -- is `mkdir "<dir>"` (incl. the Windows `if not exist "<dir>" mkdir "<dir>"`
    -- form) to ensure their data dir exists — route that to the sandboxed
    -- makeDirectory. Anything else is a no-op. Returns 0 like a shell success,
    -- so callers checking the result don't treat it as failure.
    function os.execute(command)
      command = tostring(command or "")
      local dir = command:match('mkdir%s+"([^"]+)"') or command:match('mkdir%s+([^"%s]+)')
      if dir then proteles.makeDirectory(dir) end
      return 0
    end
    """
}
