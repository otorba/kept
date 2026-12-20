import Foundation

/// Diagnostics for one answer. Typed text stays in the session.
public struct StudyAttempt: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, Sendable { case flashcards, learn, write, review, test, match, focus, spelling }
    public enum Prompt: String, Codable, Sendable { case selfGrade, choice, trueFalse, typing, cloze, pair }
    public enum Outcome: String, Codable, Sendable { case correct, wrong, blank, typo, acceptedTypo, overridden }

    public let mode: Mode
    public let prompt: Prompt
    public let outcome: Outcome
    public let ms: Int?
    public let confusedWith: CardID?
    public let retry: Bool?
    public let hint: Bool?

    public init(mode: Mode, prompt: Prompt, outcome: Outcome, ms: Int? = nil,
                confusedWith: CardID? = nil, retry: Bool = false, hint: Bool = false) {
        self.mode = mode
        self.prompt = prompt
        self.outcome = outcome
        self.ms = ms
        self.confusedWith = confusedWith
        self.retry = retry ? true : nil
        self.hint = hint ? true : nil
    }
}
