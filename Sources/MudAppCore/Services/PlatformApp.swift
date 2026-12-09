#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// The few questions the session services ask the platform about the running
/// app: is it frontmost, is VoiceOver on, and how to post an announcement.
/// The macOS answers are exactly what the services asked AppKit before they
/// moved here (I0b); iOS answers with UIKit's equivalents.
@MainActor
enum PlatformApp {
    /// Whether Proteles is the active (frontmost) app.
    static var isActive: Bool {
        #if os(macOS)
            NSApp.isActive
        #else
            UIApplication.shared.applicationState == .active
        #endif
    }

    /// Whether VoiceOver is running.
    static var isVoiceOverRunning: Bool {
        #if os(macOS)
            NSWorkspace.shared.isVoiceOverEnabled
        #else
            UIAccessibility.isVoiceOverRunning
        #endif
    }

    /// VoiceOver announcement: speaks + brailles per the user's AT settings.
    /// `interrupt` maps to announcement priority on macOS (high cuts in;
    /// medium queues per VoiceOver's own policy). iOS has no priority field;
    /// a non-interrupting announcement asks to queue behind current speech.
    static func announce(_ text: String, interrupt: Bool) {
        #if os(macOS)
            guard let element = NSApp.mainWindow ?? NSApp.windows.first else { return }
            NSAccessibility.post(
                element: element,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: text,
                    .priority: interrupt
                        ? NSAccessibilityPriorityLevel.high.rawValue
                        : NSAccessibilityPriorityLevel.medium.rawValue
                ]
            )
        #else
            let announcement = NSAttributedString(
                string: text,
                attributes: [.accessibilitySpeechQueueAnnouncement: !interrupt]
            )
            UIAccessibility.post(notification: .announcement, argument: announcement)
        #endif
    }
}
