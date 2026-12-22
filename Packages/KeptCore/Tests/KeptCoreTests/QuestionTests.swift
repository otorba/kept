import Testing
@testable import KeptCore

@Suite struct QuestionTests {
    private let term = Card(id: card("x"), front: "push back (on)", back: "disagree", example: "We push back today.")

    @Test func optionalAndSpelling() {
        for answer in ["  PUSH    back", "push back on", "push back (on)", "psuh back", "push bak"] {
            #expect(term.accepts(answer, vocabulary: true, allowTypo: true))
        }
        #expect(!term.accepts("push back at", vocabulary: true, allowTypo: true))
        #expect(!term.accepts("psuh back", vocabulary: true, allowTypo: false))
        #expect(!term.accepts("push back", vocabulary: false, allowTypo: true))
        #expect(term.missingTerm == "We ______ today.")
    }

    @Test func contextHidesEveryOccurrenceAndNeedsARealCue() {
        var card = term
        card.example = "Push back on the deadline, then push back on cost."
        #expect(card.missingTerm == "______ the deadline, then ______ cost.")
        card.example = "Push back!"
        #expect(card.missingTerm == nil)
        card.front = "art"
        card.example = "Start with art today."
        #expect(card.missingTerm == "Start with ______ today.")
        card.example = "Start the party."
        #expect(card.missingTerm == nil)
        card.front = "C++"
        card.example = "We use C++ here."
        #expect(card.missingTerm == "We use ______ here.")
    }

    @Test func multipleExamplesAndOptionalWords() {
        var card = term
        card.examples = ["We push back on pricing.", "They object to the fee."]
        card.alternatives = ["object"]
        #expect(card.spokenTerm == "push back on")
        #expect(card.missingTerm(startingAt: 1) == "We ______ pricing.")
        #expect(card.missingTerm(startingAt: 2) == "They ______ to the fee.")
        #expect(card.accepts("object", vocabulary: true, allowTypo: false))
        #expect(!card.accepts("objet", vocabulary: true, allowTypo: false))
    }

    @Test func noAmbiguousAnswers() {
        let bank = QuestionBank(cards: [term, Card(id: card("y"), front: "object", back: term.back)])
        #expect(bank.choices(for: term).isEmpty)
        #expect(bank.matchPairs().count == 1)
        let test = bank.test(cards: [term], vocabulary: true)
        #expect(test.first?.accepts("push back") == true)
        #expect(test.first?.accepts("") == false)
    }

    @Test func trueFalseNeedsAnotherDefinition() throws {
        #expect(QuestionBank(cards: [term]).trueFalse(for: term, vocabulary: true) == nil)
        let bank = QuestionBank(cards: [term, Card(id: card("y"), front: "ramp up", back: "increase")])
        let question = try #require(bank.trueFalse(for: term, vocabulary: true))
        #expect(question.accepts(question.answer))
    }

    @Test func mixedQuestionsUseEachCardOnce() {
        let cards = (0..<12).map { Card(id: card("c\($0)"), front: "term\($0)", back: "d\($0)", example: "A term\($0).") }
        let bank = QuestionBank(cards: cards)
        let questions = bank.test(cards: cards, vocabulary: true)
        #expect(Set(questions.map(\.id)).count == 10)
        #expect(questions.allSatisfy { $0.accepts($0.answer) && !$0.accepts("") })
        #expect(bank.matchPairs().count == 6)
        for card in cards {
            let choices = bank.choices(for: card)
            #expect(Set(choices).count == 4)
            #expect(choices.contains(card.front))
        }
    }
}
