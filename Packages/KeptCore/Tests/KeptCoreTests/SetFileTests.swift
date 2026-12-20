import Foundation
import Testing
@testable import KeptCore

@Suite struct SetFileTests {
    private func decode(_ json: String) throws(SetFileError) -> SetFile.Decoded {
        try SetFile.decode(Data(json.utf8))
    }

    @Test func vocabularyVariantsSurviveSavingAndAvoidAmbiguousChoices() throws {
        let set = try decode("""
        {"format":"flashcards/1","title":"Words","kind":"vocabulary","cards":[
        {"id":"one","front":"postpone","back":"delay","example":"Not a cue.","alternatives":[" put off ","PUT OFF","  "],"examples":["We put off the trip.","Not a cue."]},
        {"id":"two","front":"put off","back":"discourage"}]}
        """).set
        let first = set.cards[0]
        #expect(first.accepts("PUT   OFF", vocabulary: true, allowTypo: false))
        #expect(!first.accepts("put off", vocabulary: false, allowTypo: false))
        #expect(first.missingTerm == "We ______ the trip.")
        let bank = QuestionBank(cards: set.cards)
        #expect(bank.choices(for: first).isEmpty)
        #expect(bank.matchPairs().count == 1)
        let encoded = SetFile.encode(set)
        let saved = String(decoding: encoded, as: UTF8.self)
        #expect(saved.contains(#""alternatives": ["put off"]"#))
        #expect(saved.contains(#""examples": ["We put off the trip."]"#))
        #expect(try SetFile.decode(encoded).set == set)
    }

    @Test func decodesTheSpecExample() throws {
        let decoded = try decode("""
        {
          "format": "flashcards/1",
          "title": "Spanish verbs",
          "kind": "vocabulary",
          "cards": [
            { "id": "k7Q2mX9aP4", "front": "hablar", "back": "to speak", "example": "Hablo español." },
            { "front": "comer", "back": "to eat" }
          ]
        }
        """)
        #expect(decoded.set.title == "Spanish verbs")
        #expect(decoded.set.kind == .vocabulary)
        #expect(decoded.set.cards.count == 2)
        #expect(decoded.set.cards[0].id == CardID("k7Q2mX9aP4"))
        #expect(decoded.set.cards[0].example == "Hablo español.")
        #expect(decoded.set.cards[1].example == nil)
        #expect(decoded.assignedIDs)
        #expect(decoded.set.cards[1].id != decoded.set.cards[0].id)
    }

    @Test func fileWithAllIDsNeedsNoWriteBack() throws {
        let decoded = try decode(#"{"format":"flashcards/1","title":"T","kind":"general","cards":[{"id":"a","front":"f","back":"b"}]}"#)
        #expect(!decoded.assignedIDs)
    }

    @Test func emptyExampleIsAbsent() throws {
        let decoded = try decode(#"{"format":"flashcards/1","title":"T","kind":"general","cards":[{"id":"a","front":"f","back":"b","example":""}]}"#)
        #expect(decoded.set.cards[0].example == nil)
    }

    @Test func ignoresUnknownFields() throws {
        let decoded = try decode(#"{"format":"flashcards/1","title":"T","kind":"general","extra":1,"cards":[{"id":"a","front":"f","back":"b","tag":"x"}]}"#)
        #expect(decoded.set.cards.count == 1)
    }

    @Test func roundTripKeepsEverything() throws {
        let set = CardSet(title: "Biology / cells", kind: .general, cards: [
            Card(id: CardID("c1")!, front: "Mitochondria", back: "Makes ATP", example: "Muscle cells have many."),
            Card(id: CardID("c2")!, front: "Ribosome \"quoted\"", back: "Builds proteins\nline two"),
        ])
        let decoded = try SetFile.decode(SetFile.encode(set))
        #expect(decoded.set == set)
        #expect(!decoded.assignedIDs)
    }

    @Test func writesTheSpecLayout() {
        let set = CardSet(title: "Spanish / verbs", kind: .vocabulary, cards: [
            Card(id: CardID("k7Q2mX9aP4")!, front: "hablar", back: "to speak", example: "Hablo español."),
            Card(id: CardID("c2")!, front: "comer", back: "to eat"),
        ])
        #expect(String(decoding: SetFile.encode(set), as: UTF8.self) == """
        {
          "format": "flashcards/1",
          "title": "Spanish / verbs",
          "kind": "vocabulary",
          "cards": [
            { "id": "k7Q2mX9aP4", "front": "hablar", "back": "to speak", "example": "Hablo español." },
            { "id": "c2", "front": "comer", "back": "to eat" }
          ]
        }

        """)
    }

    @Test func writesEmptySet() throws {
        let set = CardSet(title: "Empty", kind: .general, cards: [])
        #expect(String(decoding: SetFile.encode(set), as: UTF8.self).contains("\"cards\": []\n}"))
        #expect(try SetFile.decode(SetFile.encode(set)).set == set)
    }

    @Test(arguments: [
        ("not json", SetFileError.notJSON),
        (#"{"title":"T","kind":"general","cards":[]}"#, .unknownFormat(nil)),
        (#"{"format":"flashcards/2","title":"T","kind":"general","cards":[]}"#, .unknownFormat("flashcards/2")),
        (#"{"format":"flashcards/1","kind":"general","cards":[]}"#, .missingField("title")),
        (#"{"format":"flashcards/1","title":"T","cards":[]}"#, .missingField("kind")),
        (#"{"format":"flashcards/1","title":"T","kind":"general"}"#, .missingField("cards")),
        (#"{"format":"flashcards/1","title":"T","kind":"poetry","cards":[]}"#, .invalidKind("poetry")),
        (#"{"format":"flashcards/1","title":"  ","kind":"general","cards":[]}"#, .emptyTitle),
        (#"{"format":"flashcards/1","title":"T","kind":"general","cards":[{"front":"f","back":"b"},{"front":" ","back":"b"}]}"#, .emptyFront(cardIndex: 1)),
        (#"{"format":"flashcards/1","title":"T","kind":"general","cards":[{"front":"f"}]}"#, .emptyBack(cardIndex: 0)),
        (#"{"format":"flashcards/1","title":"T","kind":"general","cards":[{"id":"bad id","front":"f","back":"b"}]}"#, .invalidCardID(cardIndex: 0)),
        (#"{"format":"flashcards/1","title":"T","kind":"general","cards":[{"id":"a","front":"f","back":"b"},{"id":"a","front":"g","back":"c"}]}"#, .duplicateCardID(CardID("a")!)),
    ])
    func rejectsInvalidFiles(json: String, expected: SetFileError) {
        #expect(throws: expected) { try decode(json) }
    }

    @Test func newIDsAvoidExplicitIDsLaterInTheFile() throws {
        // A generator whose first id equals the explicit id of the second card.
        struct Replay: RandomNumberGenerator {
            var values: [UInt64]
            var index = 0
            mutating func next() -> UInt64 {
                defer { index += 1 }
                return index < values.count ? values[index] : UInt64(index) &* 0x9E37_79B9_7F4A_7C15
            }
        }
        var probe = Replay(values: [])
        let first = CardID.random(using: &probe)
        var generator = Replay(values: [])
        let json = #"{"format":"flashcards/1","title":"T","kind":"general","cards":[{"front":"f","back":"b"},{"id":"\#(first)","front":"g","back":"c"}]}"#
        let decoded = try SetFile.decode(Data(json.utf8), using: &generator)
        #expect(decoded.set.cards[0].id != first)
        #expect(decoded.set.cards[1].id == first)
    }
}
