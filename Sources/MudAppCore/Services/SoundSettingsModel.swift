import MudCore
import Observation

/// The event-sound settings an iOS screen edits (I9): `soundpack.json`, the
/// same file `spset`, `spmute` and the Mac's Audio settings change. Saving
/// tells the running soundpack to read it again.
@MainActor
@Observable
public final class SoundSettingsModel {
    /// The soundpack plugin's id.
    public static let pluginID = "com.proteles.soundpack"

    public var config: SoundpackConfig
    @ObservationIgnored private let session: SessionController
    @ObservationIgnored private let cuePlayer: CuePlayerController

    public init(session: SessionController, cuePlayer: CuePlayerController) {
        self.session = session
        self.cuePlayer = cuePlayer
        config = SoundpackConfig.load(from: try? SoundpackConfig.defaultURL())
    }

    public var isOn: Bool {
        get { !config.muted }
        set {
            config.muted = !newValue
            save()
        }
    }

    /// 0…100. Saved when the slider is let go, not at every step.
    public var volume: Double {
        get { Double(config.globalVolume) }
        set { config.globalVolume = Int(newValue) }
    }

    public func save() {
        config.save(to: try? SoundpackConfig.defaultURL())
        Task { [session] in await session.reloadNativePluginConfig(id: Self.pluginID) }
    }

    /// Play `cue` as it would play in the game, even while sounds are off.
    public func preview(_ cue: SoundCue) {
        cuePlayer.play(cue)
    }
}
