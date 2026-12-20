import Foundation
import TabularData

public enum CardImport {
    public static let prompt = """
    Make a flashcard set about [TOPIC] with 12 cards.
    Answer with JSON only. Use this format:
    { "format": "flashcards/1", "title": "...", "kind": "vocabulary", "cards": [
      { "front": "...", "back": "...", "example": "...", "examples": [], "alternatives": [] }
    ] }
    Use examples for additional sentences and alternatives for interchangeable answers only.
    """

    public enum Failure: LocalizedError {
        case columns, invalidRow(Int), invalidDeck, missingZstd

        public var errorDescription: String? {
            switch self {
            case .columns: "Use two or three columns separated by commas or tabs."
            case .invalidRow(let row): "Check the term and definition in row \(row)."
            case .invalidDeck: "Kept could not read the Anki collection in this package."
            case .missingZstd: "This Anki package needs zstd. Install it or export the deck with older Anki compatibility."
            }
        }
    }

    public static func delimited(_ text: String) throws -> [Card] {
        let delimiter: Character = text.contains("\t") ? "\t" : ","
        let options = CSVReadingOptions(hasHeaderRow: false, nilEncodings: [""], delimiter: delimiter)
        let types: [String: CSVType] = ["Column 0": .string, "Column 1": .string, "Column 2": .string]
        let table = try DataFrame(csvData: Data(text.utf8), types: types, options: options)
        guard (2...3).contains(table.columns.count) else { throw Failure.columns }
        var cards: [Card] = []
        for (index, row) in table.rows.enumerated() {
            guard let front = row[0] as? String, let back = row[1] as? String,
                  !front.isBlank, !back.isBlank else { throw Failure.invalidRow(index + 1) }
            if index == 0, [["front", "back"], ["term", "definition"]].contains([front.lowercased(), back.lowercased()]) {
                continue
            }
            let example = table.columns.count == 3 ? row[2] as? String : nil
            cards.append(Card(id: .random(), front: front, back: back, example: example))
        }
        return cards
    }
}
