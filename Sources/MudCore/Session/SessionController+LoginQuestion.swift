import Foundation

/// The question the game is waiting on at login, for the views to show (#126).
public final class LoginQuestions: Sendable {
    /// The question as it stands, or nil once it's answered or gone.
    public let updates: AsyncStream<Line?>
    let continuation: AsyncStream<Line?>.Continuation

    init() {
        (updates, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }
}

/// What ``SessionController`` keeps about it, per connection.
struct LoginQuestionState {
    /// The unfinished text being waited on, or showing.
    var text = ""
    var isShowing = false
    /// Text autologin has just answered: not worth showing.
    var answered = ""
    var wait: Task<Void, Never>?
}

/// Aardwolf's login questions (`What be thy name, adventurer? `, `Password: `,
/// `Choose your race…`) don't end their line, and a line is only shown once it
/// ends. So a player creating a character couldn't see what was being asked.
///
/// Until the character is in the game, unfinished text that has stood for
/// ``loginQuestionDelay`` is published for the views to show under the output.
/// Answering it moves it into the output, above the answer. After that point
/// nothing here runs: ordinary lines do arrive in pieces, and what the game
/// leaves unfinished in play is its prompt (``PromptFixer``).
extension SessionController {
    /// Long enough that a line merely arriving in two pieces rarely shows.
    static let loginQuestionDelay: Duration = .milliseconds(300)

    /// After each chunk: start waiting on new unfinished text, or drop what's
    /// gone. `answeredByAutologin`: autologin answered one just now, so its
    /// text only stands until the game moves on.
    func updateLoginQuestion(newLines: [Line], answeredByAutologin: Bool) {
        guard !seenCharInGame else {
            clearLoginQuestion()
            return
        }
        let text = pipeline.pendingLineText
        if answeredByAutologin {
            loginQuestion.answered = text
        } else if !newLines.isEmpty {
            // Asked again, on a line of its own: the answer wasn't taken.
            loginQuestion.answered = ""
        }
        // After a finished line it's a new question, even in the same words.
        guard text != loginQuestion.text || !newLines.isEmpty else { return }
        hideLoginQuestion()
        loginQuestion.text = text
        guard text != loginQuestion.answered,
              !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        loginQuestion.wait = Task { [weak self] in
            try? await Task.sleep(for: Self.loginQuestionDelay)
            guard !Task.isCancelled else { return }
            await self?.showLoginQuestion()
        }
    }

    private func showLoginQuestion() {
        guard !seenCharInGame, let line = pipeline.unfinishedLine, line.text == loginQuestion.text
        else { return }
        loginQuestion.isShowing = true
        loginQuestions.continuation.yield(line)
    }

    private func hideLoginQuestion() {
        loginQuestion.wait?.cancel()
        loginQuestion.wait = nil
        guard loginQuestion.isShowing else { return }
        loginQuestion.isShowing = false
        loginQuestions.continuation.yield(nil)
    }

    /// The player answered: the question joins the output as a line, before
    /// the answer does. Only one that's showing: anything else may still be
    /// arriving.
    func settleLoginQuestion() async {
        guard loginQuestion.isShowing else { return }
        hideLoginQuestion()
        loginQuestion.text = ""
        if let line = pipeline.settleUnfinishedLine() {
            await processLines([line])
        }
    }

    /// In the game, or disconnected.
    func clearLoginQuestion() {
        guard !loginQuestion.text.isEmpty || !loginQuestion.answered.isEmpty
            || loginQuestion.wait != nil || loginQuestion.isShowing else { return }
        hideLoginQuestion()
        loginQuestion = LoginQuestionState()
    }
}
