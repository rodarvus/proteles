#if os(iOS)
    import AVFoundation
    import os

    /// How Proteles shares the device's sound on iOS (I9, #103; D-149).
    ///
    /// The category is `ambient`: Proteles's sounds mix with other apps'
    /// audio, and Silent Mode and the lock screen silence them. The system's
    /// default, `soloAmbient`, would stop the player's music at the first cue.
    /// Speech uses the same session, so it behaves the same way.
    ///
    /// A call, Siri or an alarm takes the session away. iOS stops what was
    /// playing and says nothing more to the players, so ``onInterrupted``
    /// lets the cue player drop them. Nothing is resumed or replayed: a sound
    /// that came due meanwhile is old news, and the next one plays.
    @MainActor
    final class AudioSessionObserver {
        private static let log = Logger(subsystem: "com.proteles", category: "AudioSession")

        /// Told why the playing sounds were stopped.
        var onInterrupted: ((String) -> Void)?
        private var tokens: [any NSObjectProtocol] = []

        init() {
            Self.configure()
            observe(AVAudioSession.interruptionNotification) { notification in
                let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let began = raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began
                return began ? "interrupted by another sound or a call" : nil
            }
            // iOS 27 deprecates the notification above for this one. Both may
            // arrive; stopping twice does nothing.
            #if compiler(>=6.4)
                if #available(iOS 27.0, *) {
                    observe(AVAudioSession.didBecomeInactiveNotification) { _ in "the audio session ended" }
                }
            #endif
            // The audio service restarted: every player is dead, and the
            // session is back to its defaults.
            observe(AVAudioSession.mediaServicesWereResetNotification) { _ in "the audio service restarted" }
        }

        isolated deinit {
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
        }

        static func configure() {
            do {
                try AVAudioSession.sharedInstance().setCategory(.ambient)
            } catch {
                log.error("ambient category refused: \(error.localizedDescription, privacy: .public)")
            }
        }

        /// Take the session back after an interruption. Playing does it by
        /// itself except right after one.
        static func reactivate() {
            try? AVAudioSession.sharedInstance().setActive(true)
        }

        /// Stop the sounds when `name` arrives and `reason` gives one.
        private func observe(
            _ name: Notification.Name, reason: @escaping @Sendable (Notification) -> String?
        ) {
            tokens.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] notification in
                guard let reason = reason(notification) else { return }
                MainActor.assumeIsolated {
                    Self.configure()
                    self?.onInterrupted?(reason)
                }
            })
        }
    }
#endif
