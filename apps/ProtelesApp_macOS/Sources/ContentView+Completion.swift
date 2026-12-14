import MudAppCore
import MudCore
import SwiftUI

/// Command-line completion vocabulary assembly. Split out of `ContentView` to
/// keep that file within the size budget; the input view calls
/// ``makeCompletionVocabulary()`` on Tab / as-you-type.
extension ContentView {
    /// Build the current completion vocabulary (the assembly lives in
    /// MudAppCore's ``CompletionVocabularyBuilder``, shared with iOS since I4).
    /// Called on Tab and as you type, so it stays cheap.
    func makeCompletionVocabulary() -> CompletionVocabulary {
        live.completionVocabulary(scripts: scripts, areaKeys: snd.areaKeys)
    }

    /// Cache S&D's area keys (off-main, one read) for `runto`/`xrt` completion
    /// (#32 A). No-op when S&D isn't installed; area data is world-wide + static,
    /// so this runs once at setup.
    func loadAreaCompletions() {
        guard snd.isInstalled else { return }
        let model = snd
        Task.detached {
            let keys = (try? SearchAndDestroyStore(
                url: SearchAndDestroyStore.defaultStoreURL()
            ).areaCompletions()) ?? []
            await MainActor.run { model.areaKeys = keys }
        }
    }
}
