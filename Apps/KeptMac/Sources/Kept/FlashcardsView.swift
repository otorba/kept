import KeptCore
import KeptUI
import SwiftUI

struct FlashcardsView: View {
    let session: Flashcards
    let finish: () -> Void
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            SessionHeader(title: session.title, mode: "Flashcards", finish: finish) {
                if let card = session.current { HearWord(card: card) }
                Text("\(session.position) of \(session.total)").monospacedDigit()
                Button("Set aside", systemImage: "archivebox") { answer(nil) }
                    .buttonStyle(ActionStyle())
            }
            GeometryReader { geo in
                Capsule().fill(Palette.accent)
                    .frame(width: geo.size.width * CGFloat(session.position) / CGFloat(session.total))
            }
            .frame(height: 3).background(Palette.border)
            if let card = session.current {
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing: compact ? 16 : 28) {
                            Button { session.flip() } label: {
                                face(card)
                                    .multilineTextAlignment(.center)
                                    .padding(.vertical, 40).padding(.horizontal, compact ? 22 : 48)
                                    .frame(maxWidth: .infinity, minHeight: compact ? max(300, geo.size.height - 164) : 380)
                                    .panel(radius: 24)
                                    .shadow(color: .black.opacity(0.06), radius: 16, y: 10)
                            }
                            .accessibilityHint("Flip card")
                            VStack(spacing: 12) {
                                if let time = session.revealedAt {
                                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 10) {
                                        ForEach(Grade.allCases, id: \.self) { grade in
                                            gradeButton(grade, interval: session.interval(for: grade, card: card, at: time))
                                        }
                                    }
                                    Text(compact ? "How well did you remember it?" : "How well did you remember it? The time shows when you see the card again.")
                                } else {
                                    Button { session.flip() } label: {
                                        HStack(spacing: 10) {
                                            Text("Show answer").font(.system(size: 15, weight: .semibold))
                                            #if os(macOS)
                                            Text("Space").font(.system(size: 12, weight: .medium))
                                                .padding(.horizontal, 8).padding(.vertical, 2)
                                                .background(.white.opacity(0.2), in: .rect(cornerRadius: 6))
                                            #endif
                                        }
                                        .foregroundStyle(.white).frame(maxWidth: compact ? .infinity : 320, minHeight: compact ? 54 : 48)
                                        .background(Palette.accent, in: .rect(cornerRadius: 12))
                                    }
                                    .keyboardShortcut(.space, modifiers: [])
                                    if !compact { Text("Say the answer in your head first.") }
                                }
                            }
                            .foregroundStyle(Palette.textSecondary)
                            .frame(minHeight: compact ? 104 : 90, alignment: compact ? .bottom : .top)
                        }
                        .frame(maxWidth: 680).padding(.horizontal, compact ? 16 : 0)
                        .padding(.vertical, compact ? 16 : 28)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    }
                    .id(card.id)
                }
            }
        }
        .background(Palette.inset.ignoresSafeArea())
        .disabled(session.saving)
        .onChange(of: session.revealedAt) { _, revealed in
            if revealed != nil, let card = session.spoken { StudyAudio.shared.speakAnswer(card) }
        }
        .fileAlert($error)
    }

    @ViewBuilder private func face(_ card: Card) -> some View {
        VStack(spacing: 18) {
            if session.revealedAt != nil {
                Text(card.front).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.accentText)
                Text(card.back).font(.system(size: 28, weight: .semibold)).tracking(-0.3)
                VocabularyNotes(card: card).font(.system(size: 15))
            } else {
                Text("Term").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                Text(card.front).font(.system(size: 44, weight: .bold)).tracking(-0.9)
                Text(compact ? "Tap the card to see the answer" : "What does it mean?").foregroundStyle(Palette.textSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func gradeButton(_ grade: Grade, interval: TimeInterval?) -> some View {
        let tint = grade == .again ? Palette.warnText : (grade == .easy ? Palette.accentText : Palette.textPrimary)
        let key = String(grade.rawValue)
        let time = interval.map {
            Duration.seconds($0).formatted(.units(allowed: [.days, .hours, .minutes, .seconds],
                                                  width: .abbreviated, maximumUnitCount: 2))
        } ?? "Set aside"
        return Button { answer(grade) } label: {
            VStack(spacing: 3) {
                Text(String(describing: grade).capitalized)
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                Text(compact ? time : "\(time) - key \(key)").font(.system(size: 12))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: compact ? 64 : 58).panel(radius: compact ? 16 : 12)
        }
        .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [])
    }

    private func answer(_ grade: Grade?) {
        Task {
            do {
                try await session.answer(grade)
                if session.current == nil { finish() }
                else if let grade { StudyAudio.shared.play(grade == .again ? .wrong : .correct) }
            } catch {
                self.error = "Could not save your progress. Check the vault folder and try again. \(error.localizedDescription)"
            }
        }
    }
}
