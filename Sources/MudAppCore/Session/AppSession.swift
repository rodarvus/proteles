import Foundation
import MudCore
import MudUI

/// One app's session and everything built around it: the `SessionController`
/// and its Lua `ScriptEngine`, the native plugins, scrollback and chat
/// persistence, session resume (#42), and the models the UI binds to.
///
/// Moved out of the macOS `ProtelesApp.init` in I0b (D-131) so the iOS app
/// builds the identical stack; the construction order is unchanged. What is
/// platform-specific comes in as ``Providers``: the native dialog, clipboard
/// and miniwindow-menu implementations the scripting engine calls into.
///
/// Built once, at app launch, on the main actor.
@MainActor
public final class AppSession {
    /// The platform's implementations of what scripts and plugins ask the app
    /// to do natively.
    public struct Providers {
        public var dialog: ScriptDialogProvider?
        public var clipboard: ClipboardProvider?
        public var miniWindowMenu: MiniWindowMenuProvider?

        public init(
            dialog: ScriptDialogProvider?,
            clipboard: ClipboardProvider?,
            miniWindowMenu: MiniWindowMenuProvider?
        ) {
            self.dialog = dialog
            self.clipboard = clipboard
            self.miniWindowMenu = miniWindowMenu
        }
    }

    /// The session. Every connect writes a replayable recording to the
    /// `Recordings` folder, unless that is off (``RecordingFiles``).
    public let session: SessionController

    /// Picks the connection transport (Direct TCP vs Aardwolf's WebSocket
    /// gateway) per the active world; kept in sync by ``WorldsModel`` and read by
    /// the session's `makeConnection` factory (#ws).
    public let transportSelector: TransportSelector

    /// The shared scripting engine (triggers/aliases/timers/Lua), wired into
    /// the session. `nil` only if the Lua runtime failed to initialise.
    public let scriptEngine: ScriptEngine?

    /// On-disk scrollback (a JSONL sidecar ring that backs the resume tail).
    public let persistence: ScrollbackPersistence?

    /// On-disk chat-capture log (#57) — the Chat window's history survives
    /// crashes/updates like scrollback does. `State/chat.sqlite`.
    public let chatPersistence: ChatPersistence?

    /// Session-resume (#42): the breadcrumb store, and the fresh token consumed
    /// at launch (non-nil only when the last run was connected and the process
    /// just restarted — an update, crash, or quick relaunch).
    public let resumeStore: ResumeTokenStore?
    public let resumeToken: ResumeToken?

    /// Profile collection + active-world selection.
    public let worlds: WorldsModel
    /// Captured chat (`comm.channel`).
    public let chat: ChatModel
    /// The active world's triggers/aliases/timers, kept in sync with the session.
    public let scripts: ScriptsModel
    /// The active world's installed MUSHclient plugins.
    public let plugins: PluginsModel
    /// Script diagnostics + REPL.
    public let luaConsole: LuaConsoleModel
    /// The graphical GMCP map.
    public let map: MapPanelModel
    /// The captured ASCII "text map".
    public let asciiMap: MapModel
    /// The live actionable state (S0b, #84), fed for the app's lifetime.
    public let actionableState: ActionableStateModel

    /// `resumePolicy`: how a launch treats the last session's breadcrumb
    /// (``ResumePolicy/afterRestart`` on macOS, ``ResumePolicy/afterSuspension``
    /// on iOS).
    public init(providers: Providers, resumePolicy: ResumePolicy = .afterRestart) {
        // Scrollback + chat persistence. A failed init disables persistence,
        // never the app.
        let persistence = Self.makeScrollbackPersistence()
        self.persistence = persistence
        let chatPersistence = Self.makeChatPersistence()
        self.chatPersistence = chatPersistence

        // Scripting engine → session. A failed Lua init disables scripting
        // but must not stop the app launching.
        let scriptEngine = try? ScriptEngine()
        self.scriptEngine = scriptEngine
        let transportSelector = TransportSelector()
        self.transportSelector = transportSelector
        let session = SessionController(
            scrollbackStore: ScrollbackStore(limit: ScrollbackPreference.current),
            scriptEngine: scriptEngine,
            autoRecord: RecordingFiles.isOn(),
            reconnectPolicy: .standard,
            autoRecordingURL: { RecordingFiles.makeURL() },
            logFileURL: { format in SessionLogFiles.makeLogURL(format: format) },
            makeConnection: { [transportSelector] in transportSelector.makeConnection() }
        )
        self.session = session

        // Register the built-in native plugins (ported from the Aardwolf
        // package). Registration is quick and completes well before connect.
        if let scriptEngine {
            Self.registerNativePlugins(on: scriptEngine, session: session, providers: providers)
        }

        // Profile store → WorldsModel. defaultStoreURL only fails if the
        // documents directory is unavailable; fall back to a temp file so the
        // app still launches.
        let storeURL = (try? ProfileStore.defaultStoreURL())
            ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("proteles-profiles.json")
        worlds = WorldsModel(
            store: ProfileStore(url: storeURL),
            transportSelector: transportSelector
        )
        chat = ChatModel(
            store: session.chatStore,
            policy: session.communicationPolicy,
            onCommand: { [session] command in await session.configureCommunication(command) }
        )
        scripts = ScriptsModel(session: session)
        plugins = PluginsModel(session: session)
        luaConsole = LuaConsoleModel(session: session)
        map = MapPanelModel(session: session)
        asciiMap = MapModel(store: session.mapStore)
        actionableState = Self.followActionableState(session: session)

        // Session resume (#42): consume the breadcrumb and, when resuming,
        // restore scrollback before persistence attaches (see
        // AppSession+Resume.swift), then attach persistence for the new session.
        let resumed = Self.resumeOnLaunch(
            persistence: persistence,
            store: session.scrollbackStore,
            chatPersistence: chatPersistence,
            chatStore: session.chatStore,
            policy: resumePolicy
        )
        resumeStore = resumed.store
        resumeToken = resumed.token
        Self.wireResumeClear(
            session: session,
            store: resumed.store,
            chatPersistence: chatPersistence
        )
    }

    /// Save plugin state (`OnPluginSaveState` + variable persist) and drain
    /// both persistence cold paths. Disconnect already saves; quitting while
    /// connected must too (`ldb on` was lost this way). The platform calls it
    /// when the app is about to end: macOS from `applicationShouldTerminate`.
    public func saveForTermination() async {
        await session.savePluginState()
        await persistence?.flushNow()
        if let result = await chatPersistence?.flushNow() {
            await session.recordNote(
                "[chat-persistence] termination \(result.summary)"
            )
        }
    }

    /// Register the built-in native plugins + the platform providers.
    /// Registration goes through the SESSION so each plugin's `install()`
    /// effects apply — engine-direct registration dropped them, which meant a
    /// launch with TTS enabled never pushed the speech policy and the
    /// soundpack's master mute never reached the cue gate (2026-06-11
    /// regression).
    private static func registerNativePlugins(
        on scriptEngine: ScriptEngine,
        session: SessionController,
        providers: Providers
    ) {
        Task {
            await session.registerNativePlugin(AardGMCPHandler())
            await session.registerNativePlugin(VitalShortcuts())
            await session.registerNativePlugin(NoteMode())
            await session.registerNativePlugin(TextSubstitution())
            await session.registerNativePlugin(CommunicationCapture(policy: session.communicationPolicy))
            await session.registerNativePlugin(ChatEcho(policy: session.communicationPolicy))
            await session.registerNativePlugin(Soundpack())
            await session.registerNativePlugin(TextToSpeech())
            await session.registerNativePlugin(AsciiMap())
            await session.registerNativePlugin(ContinentBigmap())
            await session.registerNativePlugin(TickTimer())
            await session.registerNativePlugin(PromptFixer())
            await session.registerNativePlugin(URLLinkify())
            await session.registerNativePlugin(InventorySerialsPlugin())
            await session.registerNativePlugin(ConsiderFeature())
            // Native `utils.*` dialogs (msgbox/inputbox/editbox/choose/file
            // pickers) for shim plugins that pop a dialog.
            await scriptEngine.setDialogProvider(providers.dialog)
            // Native pasteboard for plugin GetClipboard/SetClipboard.
            await scriptEngine.setClipboardProvider(providers.clipboard)
            // Native synchronous popup for miniwindow WindowMenu.
            await scriptEngine.setMiniWindowMenuProvider(providers.miniWindowMenu)
        }
    }

    /// Scrollback persistence (#66 → #65 follow-up): a flat JSONL sidecar ring
    /// (crash safety, 250 ms appends) that backs the resume tail. The former
    /// SQLite/FTS index was removed — it caused write-amplification incidents
    /// and had no UI consumer (see ``ScrollbackPersistence``).
    private static func makeScrollbackPersistence() -> ScrollbackPersistence? {
        do {
            return try ScrollbackPersistence(sidecarURL: ScrollbackSidecar.defaultURL())
        } catch {
            NSLog("[Proteles] persistence init failed: \(error)")
            return nil
        }
    }

    /// Chat persistence (#57): its own database + 30-day retention; cold
    /// 60 s flush cadence (#66).
    private static func makeChatPersistence() -> ChatPersistence? {
        do {
            return try ChatPersistence(
                database: ChatDatabase(url: ChatDatabase.defaultLocation())
            )
        } catch {
            NSLog("[Proteles] chat persistence init failed: \(error)")
            return nil
        }
    }

    /// A model fed the session's state snapshots for the app's lifetime, so
    /// the State inspector shows the latest state whenever it opens.
    private static func followActionableState(session: SessionController) -> ActionableStateModel {
        let model = ActionableStateModel()
        Task { @MainActor in
            await model.run(states: session.actionableStates)
        }
        return model
    }
}
