import KeptCore
import KeptUI
import SwiftUI

struct FlashcardsView: View {
    let session: Flashcards
    let finish: () -> Void
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Button("End session", systemImage: "chevron.left", action: finish)
                    .buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                Text(session.title).fontWeight(.semibold).lineLimit(1)
                Text("Flashcards").foregroundStyle(Palette.textSecondary)
                Spacer()
                Button("Set aside", systemImage: "archivebox") { answer(nil) }
                    .buttonStyle(ActionStyle())
                Text("\(session.position) of \(session.total)").monospacedDigit()
            }
            .padding(.horizontal, 20).frame(height: 52)
            GeometryReader { geo in
                Capsule().fill(Palette.accent)
                    .frame(width: geo.size.width * CGFloat(session.position) / CGFloat(session.total))
            }
            .frame(height: 3).background(Palette.border)
            if let card = session.current {
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing: 28) {
                            Button { session.flip() } label: {
                                face(card)
                                    .multilineTextAlignment(.center)
                                    .padding(.vertical, 40).padding(.horizontal, 48)
                                    .frame(maxWidth: .infinity, minHeight: 380)
                                    .panel(radius: 24)
                                    .shadow(color: .black.opacity(0.06), radius: 16, y: 10)
                            }
                            .accessibilityHint("Flip card")
                            VStack(spacing: 12) {
                                if let time = session.revealedAt {
                                    HStack(spacing: 10) {
                                        ForEach(Grade.allCases, id: \.self) { grade in
                                            gradeButton(grade, interval: session.interval(for: grade, card: card, at: time))
                                        }
                                    }
                                    Text("How well did you remember it? The time shows when you see the card again.")
                                } else {
                                    Button { session.flip() } label: {
                                        HStack(spacing: 10) {
                                            Text("Show answer").font(.system(size: 15, weight: .semibold))
                                            Text("Space").font(.system(size: 12, weight: .medium))
                                                .padding(.horizontal, 8).padding(.vertical, 2)
                                                .background(.white.opacity(0.2), in: .rect(cornerRadius: 6))
                                        }
                                        .foregroundStyle(.white).frame(width: 320, height: 48)
                                        .background(Palette.accent, in: .rect(cornerRadius: 12))
                                    }
                                    .keyboardShortcut(.space, modifiers: [])
                                    Text("Say the answer in your head first.")
                                }
                            }
                            .foregroundStyle(Palette.textSecondary)
                            .frame(height: 90, alignment: .top)
                        }
                        .frame(maxWidth: 680)
                        .padding(.vertical, 28)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    }
                    .id(card.id)
                }
            }
        }
        .background(Palette.inset.ignoresSafeArea())
        .disabled(session.saving)
        .fileAlert($error)
    }

    @ViewBuilder private func face(_ card: Card) -> some View {
        VStack(spacing: 18) {
            if session.revealedAt != nil {
                Text(card.front).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.accentText)
                Text(card.back).font(.system(size: 28, weight: .semibold)).tracking(-0.3)
                if let example = card.example {
                    Text(example).font(.system(size: 15)).italic().foregroundStyle(Palette.textSecondary)
                }
            } else {
                Text("Term").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                Text(card.front).font(.system(size: 44, weight: .bold)).tracking(-0.9)
                Text("What does it mean?").foregroundStyle(Palette.textSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func gradeButton(_ grade: Grade, interval: TimeInterval) -> some View {
        let tint = grade == .again ? Palette.warnText : (grade == .easy ? Palette.accentText : Palette.textPrimary)
        let key = String(grade.rawValue)
        let time = Duration.seconds(interval).formatted(.units(allowed: [.days, .hours, .minutes, .seconds],
                                                               width: .abbreviated, maximumUnitCount: 2))
        return Button { answer(grade) } label: {
            VStack(spacing: 3) {
                Text(String(describing: grade).capitalized)
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                Text("\(time) - key \(key)").font(.system(size: 12))
            }
            .frame(maxWidth: .infinity, minHeight: 58).panel()
        }
        .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [])
    }

    private func answer(_ grade: Grade?) {
        Task {
            do {
                try await session.answer(grade)
                if session.current == nil { finish() }
            } catch {
                self.error = "Could not save your progress. Check the vault folder and try again. \(error.localizedDescription)"
            }
        }
    }
}
