import Foundation

/// Connecting: opening a connection and starting the inbound pipeline, shared
/// by a user-initiated connect and the autoreconnect loop. Moved out of the
/// core actor file (pure code motion, #87) to keep it within the file-length
/// budget.
public extension SessionController {
    /// True if MCCP2 has been negotiated and the inbound byte stream is
    /// currently being decompressed.
    var isCompressionActive: Bool {
        pipeline.isCompressionActive
    }

    /// Open a connection and start the inbound processing pipeline. If
    /// ``autoRecord`` is true and no manual recording is in progress, opens a
    /// fresh recording at ``autoRecordingURL`` so the capture starts from byte
    /// one (covering the telnet + MCCP2 handshake — what makes it replayable).
    func connect(
        to endpoint: NetworkConnection.Endpoint,
        autologin plan: AutologinPlan? = nil
    ) async throws {
        guard connection == nil else {
            throw SessionError.alreadyConnected
        }
        // A fresh user-initiated connect cancels in-flight backoff + latches.
        reconnectTask?.cancel()
        reconnectTask = nil
        isReconnecting = false
        userInitiatedDisconnect = false
        reconnectPendingResume = false
        expectsCleanClose = false
        quitSentAt = nil
        endedByPlayerMirror.withLock { $0 = false }
        lastEndpoint = endpoint
        // `new` must never be sent again by a reconnect (D-153).
        lastAutologinPlan = plan?.isOneTime == true ? nil : plan

        try await establish(to: endpoint, autologin: plan, surfaceFailureState: true)
    }

    /// Establish a connection and start the inbound pipeline. Shared by
    /// the user-initiated ``connect(to:autologin:)`` and the autoreconnect
    /// loop. When `surfaceFailureState` is true a failure emits
    /// `.disconnected`; the reconnect loop passes false so the UI stays on
    /// `.connecting` between attempts.
    internal func establish(
        to endpoint: NetworkConnection.Endpoint,
        autologin plan: AutologinPlan?,
        surfaceFailureState: Bool
    ) async throws {
        pipeline.reset()
        autologin = plan.map { AutologinState(plan: $0, phase: .awaitingUsername) }
        pluginsConnectFired = false // per-connection; pluginsLoaded persists across reconnects
        nawsEnabled = false // re-negotiated each connection; the window size itself persists
        serverEcho = false // telnet options start afresh: a new connection echoes locally
        sentExitsTag = false
        richExitsCardinals = []
        richExitsCustomExits = []
        sentHelpsTagOption = false
        feedSetup = FeedSetupSession()
        resetGlobalQuests()
        helpCaptureActive = false
        helpCaptureBuffer = []
        marketTagCaptureActive = false
        marketTagCaptureBuffer = []
        marketCommandCapture = nil
        queuedMarketCommandCaptures = []
        recentDisplayedLines = [] // a fresh connection's `tts last` never replays the old session
        lastSpokenLineText = nil
        lastSpokenVitals = nil
        await gmcpState.reset()
        latestGMCPByPackage.removeAll()
        // chatStore deliberately NOT reset: chat history is persistent (#57),
        // so like scrollback it spans reconnects — wiping it here would also
        // discard a freshly-restored resume backlog on the first connect.
        await mapStore.reset()

        let conn = makeConnection()
        connection = conn
        // Re-publish this connection's state transitions onto the durable
        // stream so the UI keeps observing across reconnects.
        stateForwardTask = Task { [weak self] in
            for await newState in conn.states {
                await self?.forwardConnectionState(newState)
            }
        }

        do {
            try await conn.connect(to: endpoint)
        } catch {
            teardownSession()
            if surfaceFailureState { updateState(.disconnected) }
            throw error
        }

        if autoRecord, recorder == nil, let url = autoRecordingURL() {
            recorder = try? SessionRecorder(url: url)
            openTranscript(pairedWith: url)
        }
        startSessionLogIfEnabled()

        startProcessingLoop(on: conn)
        restartTimerLoop()
    }
}
