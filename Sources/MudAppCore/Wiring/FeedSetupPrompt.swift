import MudCore
import MudUI
import SwiftUI

/// #87's one-time feed-setup offer, as a self-contained modifier (like the
/// mapper-migration prompt): it presents ``FeedSetupSheet`` for each offer the
/// session emits, and turns "Clean Aardwolf tag markers" on when the player
/// accepts, so the families just turned on don't show their raw markers.
/// ``SessionWiring`` already pushes that preference into the session when it
/// changes.
private struct FeedSetupPrompt: ViewModifier {
    let session: SessionController
    @State private var offer: FeedOffer?
    @AppStorage("gagTagLines") private var gagTagLines = false

    func body(content: Content) -> some View {
        content
            .task {
                for await event in session.feedSetupEvents {
                    switch event {
                    case .offer(let next): offer = next
                    case .enableCleanMarkers: gagTagLines = true
                    }
                }
            }
            .sheet(item: $offer) { current in
                FeedSetupSheet(offer: current) { choice, dontCheckAgain in
                    offer = nil
                    Task { await session.respondToFeedOffer(
                        current,
                        choice: choice,
                        dontCheckAgain: dontCheckAgain
                    ) }
                }
            }
    }
}

public extension View {
    /// Present #87's one-time feed-setup offer for `session`.
    func feedSetupPrompt(session: SessionController) -> some View {
        modifier(FeedSetupPrompt(session: session))
    }
}
