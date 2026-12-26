import Foundation
import MudAppCore
import MudCore
import MudUI
import Observation

/// A player's way into the game (#127, D-153), for the session screen: the
/// answers to offer, whether they're logging in by hand, and the login they
/// typed, to offer saving.
@MainActor
@Observable
final class ArrivalModel {
    /// The answers to the question waiting now.
    private(set) var answers: LoginAnswers?
    /// The player is answering the game's questions themselves. Until they're
    /// in, the controls stay away: none of them does anything yet.
    private(set) var isByHand = false
    /// Counts entries into the game, for the screen to act on each.
    private(set) var entries = 0
    /// The login to offer saving. Holds the password until it's answered.
    private(set) var offer: TypedLogin?

    private static func declinedKey(_ character: String) -> String {
        "saveLoginDeclined.\(character.lowercased())"
    }

    /// A question is waiting for the player.
    func questionAsked() {
        isByHand = true
    }

    /// The connection ended: nothing here outlives it.
    func disconnected() {
        answers = nil
        isByHand = false
        offer = nil
    }

    func declineOffer() {
        if let offer { UserDefaults.standard.set(true, forKey: Self.declinedKey(offer.character)) }
        offer = nil
    }

    /// Save the offered login for `world`, and use it if the link drops.
    func acceptOffer(for world: WorldProfile?, worlds: WorldsModel, session: SessionController) async {
        guard let login = offer else { return }
        offer = nil
        guard let world else { return }
        await worlds.saveLogin(character: login.character, password: login.password, for: world.id)
        await session.rememberLogin(AutologinPlan(username: login.character, password: login.password))
    }

    /// Follow the answers on offer. This and the next two run for the app's
    /// lifetime.
    func followAnswers(_ updates: ArrivalUpdates) async {
        for await answers in updates.answers {
            self.answers = answers
            if answers != nil { isByHand = true }
        }
    }

    func followEntries(_ updates: ArrivalUpdates) async {
        for await inGame in updates.inGame where inGame {
            answers = nil
            entries += 1
            UserDefaults.standard.set(true, forKey: StartScreenRule.hasPlayedKey)
        }
    }

    func followTypedLogins(_ updates: ArrivalUpdates) async {
        for await login in updates.typedLogins {
            let declined = UserDefaults.standard.bool(forKey: Self.declinedKey(login.character))
            if !declined { offer = login }
        }
    }

    /// The screen has acted on an entry: the controls may come.
    func arrived() {
        isByHand = false
    }
}
