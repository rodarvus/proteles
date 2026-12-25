import Foundation

extension LuaRuntime {
    /// The `proteles.*` functions exposed to scripts; the rawValue is the
    /// closure upvalue the C dispatcher routes on. Module-internal so the
    /// host-dispatch extension can switch on it. Lives in its own file (the
    /// case list keeps growing) so ``LuaRuntime`` stays within the file budget.
    enum HostFunction: Int32 {
        case send = 1
        case sendNoEcho
        case execute
        case echo
        case note
        case onEvent
        case raiseEvent
        case onBroadcast
        case broadcast
        case export
        case call
        case getVar
        case setVar
        case deleteVar
        case info
        case pluginID
        case getPluginVar
        case varList
        case compileChunk
        case moduleSource
        case sendGMCP
        case isConnected
        case jsonDecode
        case jsonEncode
        case echoAard, echoAnsi, simulate
        case colourNote, styledColourNote, hyperlink, mapperCall, chatCapture
        case colourNameToRGB, rgbColourToName, adjustColour
        case createGUID, uniqueID
        case lineCount, linesInBuffer, lineInfo, styleInfo, recentLines
        case deleteLines, setCommandInput, pasteCommandInput, setCommandSelection, getDeviceCaps
        // Trigger/alias/timer introspection (see LuaRuntime+AutomationInfo.swift).
        // The *Info calls are synchronous queries returning a field value; the
        // *List calls return a Lua array via the registry-ref bridge; resetTimer
        // re-arms a timer's countdown (a deferred control effect).
        case triggerInfo, aliasInfo, timerInfo
        case triggerList, aliasList, timerList, pluginTriggerList
        /// rex (PCRE) shim → ICU via PatternMatcher: compile-validate + match.
        case regexValid, regexMatch
        // Option-name getters (GetTriggerOption/GetAliasOption/GetTimerOption)
        // and the plugin-scoped GetPluginTriggerInfo — all synchronous snapshot
        // queries alongside the *Info family.
        case triggerOption, aliasOption, timerOption, pluginTriggerInfo
        case resetTimer
        /// SetAliasOption mutates the alias engine (a deferred control effect,
        /// like setTriggerOption); stopEvaluatingTriggers + trace are effects too.
        case setAliasOption, stopEvaluatingTriggers, trace
        /// Plugin management: pluginList/pluginSupports are synchronous queries
        /// over the loaded-plugin set; unloadPlugin/connect are control effects.
        case pluginList, pluginSupports, pluginInfo, unloadPlugin, enablePlugin, connect
        /// The configured output font name (GetAlphaOption("output_font_name")).
        case outputFontName
        case sqliteAllowed
        case mapperMergeSQL
        case publish
        case enableTrigger, enableTimer, enableGroup, doAfter
        case addTrigger, setTriggerGroup, enableAlias, removeTrigger, removeAlias, monotonic, addAlias
        case setTriggerOption
        case notify
        case openBrowser
        case button
        case fileExists, makeDirectory, reloadPlugin, changeDirectory
        case aardwolfTelnet
        case readFile, writeFile, refusesCodeWrite
        case dialog, accelerator, http
        case clipboardGet, clipboardSet
        case databaseDir
        case isPluginInstalled
        case sndCall
        case playSound
        case speak
        // MUSHclient miniwindow surface (see LuaRuntime+MiniWindow.swift). The
        // draw/lifecycle calls mutate the runtime's retained scene state; the
        // *Info/*Width calls are synchronous queries that return a value.
        case windowCreate, windowShow, windowDelete, windowResize, windowPosition, windowSetZOrder
        case windowRectOp, windowText, windowLine, windowSetPixel, windowGetPixel, windowFont
        case windowTextWidth, windowInfo, windowFontInfo
        case windowList, windowInfoList, windowFontList, windowImageList, windowHotspotList
        case windowAddHotspot, windowDeleteHotspot, windowDeleteAllHotspots
        case windowMoveHotspot, windowHotspotInfo
        case windowDragHandler, windowScrollwheelHandler, windowMenu
        case windowLoadImage, windowDrawImage, windowImageInfo, windowImageFromWindow, windowWrite,
             windowFilter, windowMergeImageAlpha, windowTransformImage, windowImageOp
        case windowCreateImage, windowGetImageAlpha
        case windowCircleOp, windowGradient, windowPolygon, windowArc, windowBezier
    }
}
