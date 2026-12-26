import MudCore
import MudUI
import SwiftUI

/// What a new player sees first (#127, D-153): make a character, or log in
/// with one. The connection details stay out of the way under Connections.
struct StartScreen: View {
    let model: ClientModel
    let onCreate: () -> Void
    let onLogIn: (LogInSheet.Login) -> Void
    /// Connect to a world picked under Connections.
    let onConnect: (WorldProfile) -> Void

    private enum Sheet: String, Identifiable {
        case logIn, connections, about
        var id: String {
            rawValue
        }
    }

    @State private var sheet: Sheet?

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)
                    introduction
                    Spacer(minLength: 32)
                    actions
                    links.padding(.top, 20)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(uiColor: .systemBackground))
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .logIn: LogInSheet(onLogIn: onLogIn)
            case .connections: ConnectionManagerView(model: model.worlds, onConnect: onConnect)
            case .about: AboutSheet(model: model)
            }
        }
    }

    private var introduction: some View {
        VStack(spacing: 12) {
            Image("StartIcon")
                .resizable()
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityHidden(true)
            Text("Aardwolf")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text("A free online world you play by reading and typing, with other people.")
                .font(.title3)
                .multilineTextAlignment(.center)
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button(action: onCreate) {
                Text("Create a Character").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .tint(.deepBlue)
            .accessibilityIdentifier("create-character")
            Button { sheet = .logIn } label: {
                Text("Log In").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.bordered)
            .tint(.primary)
            .accessibilityIdentifier("log-in")
        }
        .buttonBorderShape(.capsule)
    }

    /// In a row where they fit, else stacked (large text).
    private var links: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                importLink
                Spacer(minLength: 0)
                connectionsLink
                Spacer(minLength: 0)
                aboutLink
            }
            VStack {
                importLink
                connectionsLink
                aboutLink
            }
        }
        .font(.subheadline)
        .foregroundStyle(.primary)
    }

    private var importLink: some View {
        link("Import from Mac…", id: "import-setup-button") { model.setupImport.showsPicker = true }
    }

    private var connectionsLink: some View {
        link("Connections", id: "connections-button") { sheet = .connections }
    }

    private var aboutLink: some View {
        link("About", id: "about-button") { sheet = .about }
    }

    private func link(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .fixedSize()
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
    }
}

/// Logging in with a character the player already has. Remembered, it becomes
/// the world's automatic login.
struct LogInSheet: View {
    struct Login {
        let character: String
        let password: String
        let remembers: Bool
    }

    let onLogIn: (Login) -> Void
    @State private var character = ""
    @State private var password = ""
    @State private var remembers = true
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field {
        case character, password
    }

    private var name: String {
        character.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isReady: Bool {
        !name.isEmpty && !password.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Character", text: $character)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .character)
                        .onSubmit { focus = .password }
                        .accessibilityIdentifier("log-in-character")
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($focus, equals: .password)
                        .onSubmit(logIn)
                        .accessibilityIdentifier("log-in-password")
                } footer: {
                    Text("Your Aardwolf character’s name and password.")
                }
                Section {
                    Toggle("Remember", isOn: $remembers)
                } footer: {
                    Text("The password is saved in the keychain.")
                }
            }
            .navigationTitle("Log In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .accessibilityIdentifier("sheet-close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Log In", action: logIn)
                        .disabled(!isReady)
                        .accessibilityIdentifier("log-in-confirm")
                }
            }
        }
        .onAppear { focus = .character }
    }

    private func logIn() {
        guard isReady else { return }
        dismiss()
        onLogIn(Login(character: name, password: password, remembers: remembers))
    }
}
