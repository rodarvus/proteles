import MudAppCore
import MudCore
import MudUI
import SwiftUI
import UserNotifications

/// ⋯ › Settings (I9, #103; D-149): the output's clean-ups, event sounds and
/// notifications, whose category list and rules editor are the Mac's, then
/// recordings and About (I10, D-150).
struct SettingsSheet: View {
    private let model: ClientModel
    @State private var sounds: SoundSettingsModel
    @AppStorage("gagTagLines") private var hidesTagMarkers = true
    @AppStorage("omitBlankLines") private var omitsBlankLines = false
    @AppStorage("notificationsEnabled") private var notificationsEnabled = false
    @AppStorage("notifyOnTells") private var notifyOnTells = true
    @AppStorage("notifyOnMention") private var notifyOnMention = true
    @AppStorage("notifyWhenFocused") private var notifyWhileInUse = true
    @AppStorage(NotificationRulesStorage.key) private var rulesData = Data()
    /// Turned off for Proteles in iOS's own Settings.
    @State private var isBlockedByiOS = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    init(model: ClientModel, cuePlayer: CuePlayerController) {
        self.model = model
        _sounds = State(initialValue: SoundSettingsModel(session: model.session, cuePlayer: cuePlayer))
    }

    var body: some View {
        NavigationStack {
            Form {
                outputSection
                soundsSection
                notificationsSection
                RecordingsSection(session: model.session)
                Section {
                    NavigationLink("About Proteles") { AboutView(model: model) }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .accessibilityIdentifier("sheet-close")
                }
            }
        }
        .task(id: "\(notificationsEnabled) \(scenePhase)") {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            isBlockedByiOS = settings.authorizationStatus == .denied
        }
    }

    private var outputSection: some View {
        Section {
            Toggle("Hide tag markers", isOn: $hidesTagMarkers)
            Toggle("Omit blank lines", isOn: $omitsBlankLines)
        } header: {
            Text("Output")
        } footer: {
            Text("Tag markers are lines and labels like {exits} that Aardwolf adds for Proteles to read. "
                + "Plugins and triggers still get everything.")
        }
    }

    private var soundsSection: some View {
        Section {
            Toggle("Play event sounds", isOn: $sounds.isOn)
            LabeledContent("Volume") {
                Slider(value: $sounds.volume, in: 0...100, step: 5) { editing in
                    if !editing { sounds.save() }
                }
            }
            NavigationLink("Categories") {
                Form {
                    SoundCategoriesSection(
                        config: $sounds.config,
                        onCommit: sounds.save,
                        preview: sounds.preview
                    )
                }
                .navigationTitle("Categories")
                .navigationBarTitleDisplayMode(.inline)
            }
        } header: {
            Text("Sounds")
        } footer: {
            Text("Sounds for tells, quests, level-ups and more. They play alongside your music, and "
                + "Silent Mode silences them. Files you put in Proteles's Sounds folder, in the Files "
                + "app, replace the built-in ones.")
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Notifications", isOn: $notificationsEnabled)
            if notificationsEnabled {
                if isBlockedByiOS {
                    Button("Allow notifications in iOS Settings…") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            openURL(url)
                        }
                    }
                }
                Toggle("Tells", isOn: $notifyOnTells)
                Toggle("When my name is mentioned", isOn: $notifyOnMention)
                NavigationLink {
                    Form { NotificationRulesSection(rules: rules) }
                        .navigationTitle("Rules")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    LabeledContent("Rules", value: "\(rules.wrappedValue.count)")
                }
                Toggle("Also while I'm using Proteles", isOn: $notifyWhileInUse)
            }
        } header: {
            Text("Notifications")
        } footer: {
            Text("iOS ends the connection soon after you leave Proteles, so most notifications come "
                + "while you're using it.")
        }
    }

    private var rules: Binding<[NotificationRule]> {
        Binding(get: { .decoded(from: rulesData) }, set: { rulesData = $0.encoded })
    }
}
