import Foundation
@testable import MudCore
import Testing

/// The Consider list while someone is watching it (the iOS peek, D-146), and
/// what it can say about the room you're in.
@Suite("ConsiderFeature — watched, and whose room the list is")
struct ConsiderWatchedTests {
    private let considerAll = ScriptEffect.sendNoEcho("consider all")

    /// Playing, in room 1 of `aylor`, auto-refresh off, nothing considered.
    private func feature(auto: ConsiderAutoMode = .off, details: String = "") -> ConsiderFeature {
        var feature = ConsiderFeature()
        _ = feature.handleCommand("conw \(auto.rawValue)")
        _ = status(&feature, state: 3)
        _ = enter(&feature, room: 1, details: details)
        return feature
    }

    private func enter(
        _ feature: inout ConsiderFeature, room: Int, zone: String = "aylor", details: String = ""
    ) -> [ScriptEffect] {
        feature.deliver(
            package: "room.info",
            json: #"{"num":\#(room),"name":"r","zone":"\#(zone)","details":"\#(details)"}"#
        )
    }

    private func status(_ feature: inout ConsiderFeature, state: Int) -> [ScriptEffect] {
        feature.deliver(package: "char.status", json: #"{"level":100,"state":\#(state)}"#)
    }

    private func finish(_ feature: inout ConsiderFeature) -> ConsiderSnapshot? {
        snapshot(feature.onLine(Line(id: LineID(0), text: ConsiderFeature.endSentinel)).effects)
    }

    private func snapshot(_ effects: [ScriptEffect]) -> ConsiderSnapshot? {
        effects.compactMap { if case .updateConsider(let snapshot) = $0 { snapshot } else { nil } }.last
    }

    // MARK: - Whose room the list is

    @Test("A room nobody considered doesn't claim to be empty")
    func listing() {
        var feature = feature()
        let entered = snapshot(enter(&feature, room: 2))
        #expect(entered?.listing == .notTaken)
        #expect(entered?.message == "Not considered yet.")

        let taking = snapshot(feature.handleCommand("conw") ?? [])
        #expect(taking?.message == "Considering…")

        let taken = finish(&feature)
        #expect(taken?.listing == .taken)
        #expect(taken?.message == "No mobs here.")

        #expect(snapshot(enter(&feature, room: 3))?.listing == .notTaken)
    }

    @Test("A status note comes first, and a list with mobs needs no message")
    func message() {
        #expect(ConsiderSnapshot(statusNote: "Safe room", listing: .taken).message == "Safe room")
        let mob = ConsiderMob(id: 1, name: "a guard", keyword: "guard")
        #expect(ConsiderSnapshot(mobs: [mob]).message == nil)
    }

    // MARK: - Watched

    @Test("Opened on a room not yet considered, it considers; opened again on its list, it doesn't")
    func opening() {
        var feature = feature()
        #expect(feature.setWatched(true, inGame: true).contains(considerAll))
        _ = finish(&feature)
        _ = feature.setWatched(false, inGame: true)
        #expect(feature.setWatched(true, inGame: true).isEmpty)
    }

    @Test("With auto-refresh off, each room entered refreshes while watched, and none after")
    func rooms() {
        var feature = feature()
        _ = feature.setWatched(true, inGame: true)
        _ = finish(&feature)
        #expect(enter(&feature, room: 2).contains(considerAll))
        _ = finish(&feature)
        _ = feature.setWatched(false, inGame: true)
        #expect(!enter(&feature, room: 3).contains(considerAll))
    }

    @Test("Watching leaves the saved setting alone")
    func settingUntouched() {
        var feature = feature()
        let saved = feature.persistentState
        let effects = feature.setWatched(true, inGame: true) + enter(&feature, room: 2)
        #expect(feature.settings.auto == .off)
        #expect(feature.persistentState.map { String(decoding: $0, as: UTF8.self).contains(#""auto":"off""#) }
            == true)
        #expect(saved != nil)
        #expect(!effects.contains(.persistPluginState(id: "com.proteles.consider")))
    }

    @Test("Opened mid-fight, it waits for the fight to end")
    func midFight() {
        var feature = feature()
        _ = status(&feature, state: 8)
        #expect(!feature.setWatched(true, inGame: true).contains(considerAll))
        #expect(status(&feature, state: 3).contains(considerAll))
    }

    @Test("Closed again mid-fight, nothing is owed")
    func closedMidFight() {
        var feature = feature()
        _ = status(&feature, state: 8)
        _ = feature.setWatched(true, inGame: true)
        _ = feature.setWatched(false, inGame: true)
        #expect(!status(&feature, state: 3).contains(considerAll))
    }

    @Test("Opened mid-walk, it considers once, where the walk ends")
    func midWalk() {
        var feature = feature()
        _ = feature.onMapperBroadcast(id: 999, text: "kinda_busy")
        #expect(!feature.setWatched(true, inGame: true).contains(considerAll))
        #expect(!enter(&feature, room: 2).contains(considerAll))
        let ended = feature.onMapperBroadcast(id: 999, text: "ok_you_can_go_now")
        #expect(ended.filter { $0 == considerAll }.count == 1)
    }

    @Test("A safe room is never considered, watched or not")
    func safeRoom() {
        var feature = feature(details: "safe")
        #expect(!feature.setWatched(true, inGame: true).contains(considerAll))
    }

    @Test("Not connected, or before any room, opening asks nothing; the first room does")
    func notConnected() {
        var offline = feature()
        #expect(offline.setWatched(true, inGame: false).isEmpty)

        var fresh = ConsiderFeature()
        _ = fresh.handleCommand("conw off")
        #expect(fresh.setWatched(true, inGame: true).isEmpty)
        _ = status(&fresh, state: 3)
        #expect(enter(&fresh, room: 1).contains(considerAll))
    }

    @Test("A new connection drops the old list; the same room is then considered afresh")
    func reconnect() {
        var feature = feature()
        _ = feature.setWatched(true, inGame: true)
        _ = finish(&feature)
        #expect(snapshot(feature.connect())?.listing == .notTaken)
        // Nothing goes out at the login prompt, nor on login's own states.
        #expect(!status(&feature, state: 1).contains(considerAll))
        #expect(!status(&feature, state: 3).contains(considerAll))
        #expect(enter(&feature, room: 1).contains(considerAll))
    }

    @Test("A run the dropped connection swallowed doesn't block the next")
    func swallowedRun() {
        var feature = feature()
        _ = feature.handleCommand("conw")
        #expect(snapshot(feature.connect())?.listing == .notTaken)
        #expect(!feature.model.considering)
    }

    @Test("Leaving the area switches `conw area` off, and the watched list still refreshes")
    func areaModeWhileWatched() {
        var feature = feature(auto: .area)
        _ = finish(&feature)
        _ = feature.setWatched(true, inGame: true)
        let effects = enter(&feature, room: 900, zone: "sirens")
        #expect(feature.settings.auto == .off)
        #expect(effects.contains(considerAll))
    }

    @Test("The registry reaches the enabled feature, and not a disabled one")
    func registry() {
        var registry = NativePluginRegistry()
        registry.register(ConsiderFeature())
        var reached = 0
        _ = registry.update(ConsiderFeature.self) { feature in
            reached += 1
            return feature.setWatched(true, inGame: false)
        }
        _ = registry.update(ConsiderFeature.self) { feature in
            if feature.isWatched { reached += 1 }
            return []
        }
        #expect(reached == 2)
        registry.setEnabled(false, id: "com.proteles.consider")
        _ = registry.update(ConsiderFeature.self) { _ in
            reached += 1
            return []
        }
        #expect(reached == 2)
    }
}
