import Foundation

/// A login the player typed by hand, offered for saving once it has worked
/// (#127, D-153). Never printed: its description leaves the password out.
public struct TypedLogin: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let character: String
    public let password: String

    public init(character: String, password: String) {
        self.character = character
        self.password = password
    }

    public var description: String {
        "TypedLogin(\(character))"
    }

    public var debugDescription: String {
        description
    }
}

/// What the app hears about a player's way into the game.
public final class ArrivalUpdates: Sendable {
    /// Whether the character is in the game (`char.status` state 3 or more).
    public let inGame: AsyncStream<Bool>
    /// The answers to the question waiting at login; nil once it's answered.
    public let answers: AsyncStream<LoginAnswers?>
    /// A login typed by hand, once it has let the character in.
    public let typedLogins: AsyncStream<TypedLogin>

    let inGameContinuation: AsyncStream<Bool>.Continuation
    let answersContinuation: AsyncStream<LoginAnswers?>.Continuation
    let typedLoginsContinuation: AsyncStream<TypedLogin>.Continuation

    init() {
        (inGame, inGameContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        (answers, answersContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        (typedLogins, typedLoginsContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }
}

/// What ``SessionController`` keeps about it. All but ``isGuiding`` is per
/// connection.
struct ArrivalState {
    /// The app asked for this (``SessionController/guideArrival()``).
    var isGuiding = false
    /// Lines received since the player last answered.
    var page: [String] = []
    /// The unfinished text last looked at.
    var text = ""
    var isShowingAnswers = false
    /// The last question that had answers, for when a refused answer brings
    /// the question back without its page.
    var last: (question: String, answers: LoginAnswers)?
    var wait: Task<Void, Never>?
    /// What the player last typed at a password question.
    var typedPassword: String?
    /// The first question has been asked: the welcome picture is over.
    var welcomeIsOver = false
    /// Until when a plugin's start-up notice is one nobody asked for.
    var noticesQuietUntil: ContinuousClock.Instant?
    /// Until when the game's reply to our own `maptype` is awaited.
    var mapTypeReplyUntil: ContinuousClock.Instant?

    /// The longest page seen is about 80 lines, with the blank ones that
    /// clear the screen.
    static let pageLimit = 200
    /// Aardwolf clears the screen before each page with 46 or more blank
    /// lines. This many in a row start a new page, which matters when the
    /// player answered ahead of the questions.
    static let clearingLines = 20

    private var blankRun = 0

    mutating func add(_ lines: [Line]) {
        for line in lines {
            if line.text.allSatisfy(\.isWhitespace) {
                blankRun += 1
                if blankRun == Self.clearingLines { page = [] }
            } else {
                blankRun = 0
            }
            page.append(line.text)
        }
        if page.count > Self.pageLimit { page.removeFirst(page.count - Self.pageLimit) }
    }
}

/// A new player's way in (#127, D-153): answers as buttons, a welcome picture
/// that fits, a typed login offered for saving, and no notices they can do
/// nothing with. Only the iOS app asks for it; the Mac's sessions are
/// unchanged.
public extension SessionController {
    /// Turn it on. Called once at launch by the iOS app.
    func guideArrival() {
        arrivalState.isGuiding = true
    }

    /// Log in with `plan` if the link drops, from now on: the player just
    /// saved the login they typed.
    func rememberLogin(_ plan: AutologinPlan) {
        guard connection != nil else { return }
        lastAutologinPlan = plan
    }
}

extension SessionController {
    static let startupNoticeWindow: Duration = .seconds(10)
    static let mapTypeReplyWindow: Duration = .seconds(5)

    // MARK: - Questions and answers

    /// After each chunk, until the character is in the game.
    func updateArrival(newLines: [Line], answeredByAutologin: Bool) {
        guard arrivalState.isGuiding, !seenCharInGame else { return }
        let text = pipeline.pendingLineText
        if answeredByAutologin {
            forgetPage()
            arrivalState.text = text
            return
        }
        guard text != arrivalState.text || !newLines.isEmpty else { return }
        arrivalState.text = text
        arrivalState.add(newLines)
        hideAnswers()
        // Autologin answers for the player.
        guard autologin == nil else { return }
        arrivalState.wait = Task { [weak self] in
            try? await Task.sleep(for: Self.loginQuestionDelay)
            guard !Task.isCancelled else { return }
            await self?.showAnswers()
        }
    }

    private func showAnswers() {
        guard !seenCharInGame, connection != nil else { return }
        let question = pipeline.pendingLineText
        if !question.allSatisfy(\.isWhitespace) { arrivalState.welcomeIsOver = true }
        guard !serverEcho else { return }
        var answers = LoginAnswers.read(question: question, page: arrivalState.page)
        let last = arrivalState.last?.question == question ? arrivalState.last?.answers : nil
        if let last, (answers?.answers.count ?? 0) < last.answers.count { answers = last }
        guard let answers else { return }
        arrivalState.last = (question, answers)
        arrivalState.isShowingAnswers = true
        arrival.answersContinuation.yield(answers)
    }

    private func hideAnswers() {
        arrivalState.wait?.cancel()
        arrivalState.wait = nil
        guard arrivalState.isShowingAnswers else { return }
        arrivalState.isShowingAnswers = false
        arrival.answersContinuation.yield(nil)
    }

    /// The player answered. A password question's answer is kept until the
    /// character is in the game, to offer saving it.
    func noteArrivalAnswer(_ command: String) {
        guard arrivalState.isGuiding, !seenCharInGame else { return }
        if serverEcho { arrivalState.typedPassword = command }
        forgetPage()
        arrivalState.text = ""
    }

    private func forgetPage() {
        arrivalState.welcomeIsOver = true
        arrivalState.page = []
        hideAnswers()
    }

    // MARK: - In the game

    func noteArrivalInGame() async {
        guard arrivalState.isGuiding else { return }
        hideAnswers()
        arrivalState.page = []
        arrivalState.noticesQuietUntil = .now + Self.startupNoticeWindow
        guard let password = arrivalState.typedPassword, !password.isEmpty else { return }
        arrivalState.typedPassword = nil
        guard let name = await gmcpState.state.base?.name, !name.isEmpty else { return }
        arrival.typedLoginsContinuation.yield(TypedLogin(character: name, password: password))
    }

    /// The connection ended.
    func resetArrival() {
        hideAnswers()
        let isGuiding = arrivalState.isGuiding
        arrivalState = ArrivalState()
        arrivalState.isGuiding = isGuiding
    }

    /// The welcome picture is still arriving: the lines before the game's
    /// first question.
    var isWelcoming: Bool {
        arrivalState.isGuiding && !arrivalState.welcomeIsOver && !seenCharInGame && connection != nil
    }

    // MARK: - Quiet

    /// Whether a note is a bundled plugin's start-up notice, on the player's
    /// way in. It stays in the transcript.
    func hidesStartupNotice(_ text: String) -> Bool {
        guard arrivalState.isGuiding else { return false }
        if seenCharInGame {
            guard let until = arrivalState.noticesQuietUntil else { return false }
            guard ContinuousClock.now < until else {
                arrivalState.noticesQuietUntil = nil
                return false
            }
        }
        return StartupNotice.matches(text)
    }

    /// A plugin is sending `command`. A new character's game doesn't know
    /// `maptype` yet, and says so.
    func noteScriptSend(_ command: String) {
        guard arrivalState.isGuiding, command.hasPrefix("maptype ") else { return }
        arrivalState.mapTypeReplyUntil = .now + Self.mapTypeReplyWindow
    }

    /// Whether `line` is that reply. The first answer after our `maptype` is
    /// ours; a later "I don't understand you" is the player's to see.
    func readsMapTypeReply(_ line: Line) -> Bool {
        guard let until = arrivalState.mapTypeReplyUntil else { return false }
        let refused = line.text.hasSuffix(", I don't understand you.")
        if refused || line.text.localizedCaseInsensitiveContains("maptype") || ContinuousClock.now > until {
            arrivalState.mapTypeReplyUntil = nil
        }
        return refused && ContinuousClock.now <= until
    }

    /// A brand-new character: level 1, never remorted or tiered. The offer to
    /// turn on game feeds waits for a later login (D-153).
    var isNewCharacter: Bool {
        guard let json = latestGMCPByPackage["char.base"]?.data(using: .utf8),
              let base = try? JSONSerialization.jsonObject(with: json) as? [String: Any]
        else { return false }
        func number(_ key: String) -> Int? {
            (base[key] as? NSNumber)?.intValue
        }
        return number("level") == 1 && number("remorts") == 0 && number("tier") == 0
    }
}

/// What the bundled plugins say about themselves as they start.
enum StartupNotice {
    private static let texts = [
        "[LevelDB] Loaded (",
        "ready; saved inventory loaded",
        "Inventory monitoring is off; enable invmon"
    ]

    static func matches(_ text: String) -> Bool {
        texts.contains { text.contains($0) }
    }
}
