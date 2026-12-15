#if os(iOS)
    import MudCore
    import UIKit

    /// The iOS dialog provider (I7, #101; D-140): the same requests as the Mac's,
    /// as UIKit alerts. The caller (the mapper, on its own executor) blocks on
    /// the answer, as MUSHclient's modal dialogs do: the alert goes up on the
    /// main thread and a semaphore hands the result back. Called on the main
    /// thread itself it can't wait without freezing the app, so it answers the
    /// safe default there (cancelled, or "ok"), as no provider would.
    public func makeScriptDialogProvider() -> ScriptDialogProvider {
        { request in
            guard !Thread.isMainThread else { return ScriptDialogAlert.cancelled(request) }
            let semaphore = DispatchSemaphore(value: 0)
            let box = ScriptDialogAlert.ResultBox(ScriptDialogAlert.cancelled(request))
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    ScriptDialogAlert.present(request) { result in
                        box.value = result
                        semaphore.signal()
                    }
                }
            }
            semaphore.wait()
            return box.value
        }
    }

    @MainActor
    enum ScriptDialogAlert {
        /// Carries the answer from the main thread to the waiting caller; the
        /// semaphore orders the write before the read.
        final class ResultBox: @unchecked Sendable {
            var value: ScriptDialogResult
            init(_ value: ScriptDialogResult) {
                self.value = value
            }
        }

        nonisolated static func cancelled(_ request: ScriptDialog) -> ScriptDialogResult {
            switch request {
            case .message: .button("ok")
            case .input: .text(nil)
            case .choose: .index(nil)
            case .openFile: .path(nil)
            }
        }

        static func present(_ request: ScriptDialog, done: @escaping (ScriptDialogResult) -> Void) {
            guard let presenter = topViewController() else { return done(cancelled(request)) }
            let alert: UIAlertController
            switch request {
            case .message(let text, let title, let buttons):
                alert = UIAlertController(
                    title: title.isEmpty ? text : title,
                    message: title.isEmpty ? nil : text,
                    preferredStyle: .alert
                )
                for (title, label) in buttonSet(buttons) {
                    let style: UIAlertAction.Style = label == "cancel" ? .cancel : .default
                    alert.addAction(UIAlertAction(title: title, style: style) { _ in done(.button(label)) })
                }
            case .input(let prompt, let title, let defaultText, _):
                alert = UIAlertController(
                    title: title.isEmpty ? prompt : title,
                    message: title.isEmpty ? nil : prompt,
                    preferredStyle: .alert
                )
                alert.addTextField { field in
                    field.text = defaultText
                    field.autocorrectionType = .no
                    field.autocapitalizationType = .none
                }
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(.text(nil)) })
                alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                    done(.text(alert?.textFields?.first?.text ?? ""))
                })
            case .choose(let prompt, let title, let items):
                alert = UIAlertController(
                    title: title.isEmpty ? prompt : title,
                    message: title.isEmpty ? nil : prompt,
                    preferredStyle: .alert
                )
                for (index, item) in items.enumerated() {
                    alert
                        .addAction(UIAlertAction(title: item, style: .default) { _ in
                            done(.index(index + 1))
                        })
                }
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(.index(nil)) })
            case .openFile:
                // No file pickers for scripts on iOS yet (plugins arrive in I8).
                return done(.path(nil))
            }
            presenter.present(alert, animated: true)
        }

        /// MUSHclient button codes → (button title, returned label).
        private static func buttonSet(_ code: Int) -> [(String, String)] {
            switch code {
            case 1: [("OK", "ok"), ("Cancel", "cancel")]
            case 3: [("Yes", "yes"), ("No", "no"), ("Cancel", "cancel")]
            case 4: [("Yes", "yes"), ("No", "no")]
            default: [("OK", "ok")]
            }
        }

        private static func topViewController() -> UIViewController? {
            let scene = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
            var top = scene?.keyWindow?.rootViewController
            while let presented = top?.presentedViewController {
                top = presented
            }
            return top
        }
    }
#endif
