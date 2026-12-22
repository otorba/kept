import KeptCore
import KeptUI
import SwiftUI

struct HearWord: View {
    let card: Card
    var labelled = false

    var body: some View {
        Button {
            StudyAudio.shared.speak(card)
        } label: {
            HStack {
                Image(systemName: "speaker.wave.2")
                if labelled { Text("Hear word").fontWeight(.semibold) }
            }
            .frame(minWidth: compact ? 44 : 30, minHeight: compact ? 44 : 30)
            .contentShape(Rectangle())
        }
        .foregroundStyle(Palette.accentText)
        .accessibilityLabel("Hear word")
        .help("Hear word")
    }
}

struct VocabularyNotes: View {
    let card: Card

    var body: some View {
        if !card.alternatives.isEmpty {
            Text("Also accepted: \(card.alternatives.joined(separator: ", "))")
                .foregroundStyle(Palette.textSecondary)
        }
        ForEach(card.allExamples, id: \.self) { sentence in
            Text(sentence).italic().foregroundStyle(Palette.textSecondary)
        }
    }
}
