import KeptCore
import KeptUI
import SwiftUI

struct SessionHeader<Actions: View>: View {
    let title: String
    let mode: String
    var back = "End session"
    let finish: () -> Void
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 16) {
            #if os(iOS)
            Button(back, systemImage: "xmark", action: finish)
                .labelStyle(.iconOnly).frame(width: 44, height: 44).panel(radius: 22)
                .contentShape(Circle()).keyboardShortcut(.cancelAction)
            #else
            Button(back, systemImage: "chevron.left", action: finish)
                .buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
            Spacer()
            Text(title).fontWeight(.semibold).lineLimit(1)
            Text(mode).foregroundStyle(Palette.textSecondary)
            #endif
            Spacer(minLength: 0)
            actions().lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, compact ? 12 : 20).frame(height: 52).font(compact ? .footnote : .body)
    }
}

struct PracticeView: View {
    let session: Practice
    let finish: () -> Void
    @State private var input = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SessionHeader(title: session.title, mode: session.review == nil ? session.mode.rawValue : "", finish: { advance(end: true) }) {
                if !session.mode.practiceOnly && session.introductions.isEmpty && session.response == nil {
                    Button("Set aside", systemImage: "archivebox") { advance(aside: true) }.buttonStyle(ActionStyle())
                }
                if !session.introductions.isEmpty {
                    Text("\(session.introductions.startIndex + 1) of \(session.introductions.endIndex)").monospacedDigit()
                } else {
                    if compact && session.mode.practiceOnly { Text(session.mode.rawValue).bold() }
                    Text(!compact && session.mode.staged ? "Round \(session.round)" : session.progress).monospacedDigit()
                }
            }
            ScrollView {
                if let word = session.introductions.first {
                    introduction(word)
                } else if let card = session.current {
                    VStack(spacing: 24) {
                        if !compact && session.mode.staged && session.review == nil {
                            HStack(spacing: compact ? 3 : 8) {
                                stage("Not seen", count: session.unseen)
                                Image(systemName: "chevron.right")
                                stage(session.mode == .study ? "Warm-up" : "Choice", count: session.choiceCount, active: session.movesToTyping)
                                Image(systemName: "chevron.right")
                                stage(session.mode == .study ? "Recall" : "Typing", count: session.typingCount, active: !session.movesToTyping)
                                Image(systemName: "chevron.right")
                                stage("Known", count: session.known)
                            }
                            .foregroundStyle(Palette.textSecondary).font(compact ? .caption2 : .body)
                        }
                        VStack(alignment: .leading, spacing: 16) {
                            if session.spelling {
                                HearWord(card: card, labelled: true)
                            } else if session.contrast != nil {
                                Text("Choose between two words").fontWeight(.semibold).foregroundStyle(Palette.accentText)
                            } else if session.statement != nil {
                                Text("True or false").fontWeight(.semibold).foregroundStyle(Palette.accentText)
                            } else if compact && session.mode.staged {
                                Text(session.title).font(.footnote.bold()).foregroundStyle(Palette.accentText)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Palette.accentSoft, in: Capsule())
                            } else if session.context == nil {
                                Text("Definition").fontWeight(.semibold).foregroundStyle(Palette.textSecondary)
                            }
                            Text(session.statement?.claim ?? session.context ?? card.back).font(.system(size: compact ? 28 : 30, weight: .semibold))
                            if session.context != nil {
                                Text(card.back).font(.headline)
                            }
                            if session.spelling {
                                Text("Listen and type the exact term.").foregroundStyle(Palette.textSecondary)
                            } else if let hint = session.hint {
                                Text("Starts with \(String(hint))").foregroundStyle(Palette.accentText)
                            } else if session.options.isEmpty {
                                Text(session.context == nil ? "Type the term." : "Type the missing term.")
                                    .foregroundStyle(Palette.textSecondary)
                            } else if session.statement == nil {
                                Text("Which term has this meaning?").foregroundStyle(Palette.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(compact ? 24 : 34).panel(radius: 24).shadow(color: .black.opacity(0.05), radius: 12, y: 7)
                        if !session.options.isEmpty {
                            answers(card)
                        } else if session.response == nil {
                            HStack {
                                TextField("Type the term", text: $input).textFieldStyle(.plain)
                                    .autocorrectionDisabled()
                                    .font(.system(size: 20)).focused($focused)
                                    .padding(.horizontal, 18).frame(height: 54)
                                    .panel(border: Palette.accent).onSubmit { session.check(input) }
                                    .onAppear { focused = true }
                                Button("Check") { session.check(input) }.buttonStyle(ActionStyle(primary: true))
                            }
                            Button("I do not know") { session.check("") }.buttonStyle(ActionStyle())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let response = session.response {
                            feedback(card, response)
                        } else if !session.options.isEmpty {
                            Text(compact ? "Tap an answer." : "Click an answer or press 1 to \(session.options.count).")
                                .foregroundStyle(Palette.textSecondary)
                        }
                    }
                    .padding(.horizontal, compact ? 16 : 0)
                    .frame(maxWidth: session.mode.staged ? 760 : 680)
                    .padding(.vertical, compact ? 18 : session.mode.staged ? 32 : 88)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .background(Palette.inset.ignoresSafeArea())
        .disabled(session.saving).fileAlert($error)
        .onChange(of: session.response) { _, response in
            guard response != nil, let card = session.current else { return }
            StudyAudio.shared.play(session.correct ? .correct : .wrong)
            if session.isVocabulary(card) { StudyAudio.shared.speakAnswer(card) }
        }
    }

    private func introduction(_ card: Card) -> some View {
        VStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 20) {
                Label("New word", systemImage: "book").font(.headline).foregroundStyle(Palette.accentText)
                HStack {
                    Text(card.front).font(.system(size: compact ? 34 : 40, weight: .bold))
                    HearWord(card: card)
                }
                Text(card.back).font(.title2)
                if !card.allExamples.isEmpty { Divider() }
                VocabularyNotes(card: card).font(.title3)
            }
            .padding(compact ? 24 : 34).frame(maxWidth: .infinity, alignment: .leading)
            .panel(radius: 24).shadow(color: .black.opacity(0.05), radius: 12, y: 7)
            Button(action: session.nextWord) {
                Text(session.introductions.count == 1 ? "Start practice" : "Next word")
                    .frame(maxWidth: .infinity, minHeight: compact ? 54 : 44)
            }
            .buttonStyle(ActionStyle(primary: true)).keyboardShortcut(.defaultAction)
            .advancesOnSpace(session.nextWord)
        }
        .padding(.horizontal, compact ? 16 : 0).frame(maxWidth: 680)
        .padding(.vertical, compact ? 18 : 88).frame(maxWidth: .infinity)
    }

    private func stage(_ title: String, count: Int, active: Bool = false) -> some View {
        Text("\(title)  **\(count)**").padding(.horizontal, compact ? 5 : 12).frame(height: 32)
            .foregroundStyle(active ? Palette.accentText : Palette.textSecondary)
            .panel(radius: 16, border: active ? Palette.accent : Palette.border,
                   fill: active ? Palette.accentSoft : Palette.surface)
    }

    private func answers(_ card: Card) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: compact ? 1 : 2), spacing: 12) {
            ForEach(session.options.enumerated(), id: \.offset) { index, text in
                let right = session.response != nil && (session.statement?.answer ?? card.front) == text
                let wrong = !right && session.response == text
                // A shortcut can outlive its question, so look the option up when it fires.
                Button { session.choose(index) } label: {
                    HStack(spacing: 12) {
                        if !compact { Text("\(index + 1)").frame(width: 24, height: 24).panel(radius: 6) }
                        Text(text).font(.system(size: compact ? 18 : 16, weight: compact ? .semibold : .medium))
                        Spacer()
                        if right || wrong { Image(systemName: right ? "checkmark" : "xmark") }
                    }
                    .padding(.horizontal, 18).frame(minHeight: 60)
                    .panel(border: right ? Palette.accent : wrong ? Palette.warnStrong : Palette.border,
                           fill: right ? Palette.accentSoft : wrong ? Palette.warnSoft : Palette.surface)
                }
                .accessibilityLabel(text)
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
            }
        }
    }

    private func feedback(_ card: Card, _ response: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            adaptiveStack(spacing: 8) {
                if !session.correct {
                    result(session.mode == .write ? "You wrote" : "You answered", text: response.isEmpty ? "No answer" : response, right: false)
                }
                HStack {
                    result(session.correct ? "Correct" : "Answer",
                           text: session.spelling ? card.spokenTerm : card.front, right: true)
                    HearWord(card: card)
                }
            }
            if session.statement != nil { Text(card.back) }
            if let other = session.contrast {
                Text("**\(other.front)** — \(other.back)").foregroundStyle(Palette.textSecondary)
            }
            VocabularyNotes(card: card)
            adaptiveStack {
                if session.dictation || (session.correct && session.movesToTyping) {
                    Text(session.mode == .study ? "Next, recall it from memory." : "The card moves to Typing.")
                } else if !session.correct { Text("The card comes back later in this session.") }
                if !compact { Spacer() }
                HStack(spacing: 12) {
                    if !session.correct && session.options.isEmpty {
                        Button { advance(override: true) } label: {
                            Text("I was correct").frame(maxWidth: compact ? .infinity : nil, minHeight: compact ? 54 : nil)
                        }.buttonStyle(ActionStyle())
                    }
                    Button { advance() } label: {
                        Text("Continue").frame(maxWidth: compact ? .infinity : nil, minHeight: compact ? 54 : nil)
                    }.buttonStyle(ActionStyle(primary: true)).keyboardShortcut(.defaultAction)
                        .advancesOnSpace { advance() }
                }
            }
        }
    }

    private func result(_ label: String, text: String, right: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).foregroundStyle(right ? Palette.accentText : Palette.warnText)
            Text(text).font(.system(size: 19, weight: .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .panel(border: right ? Palette.accent : Palette.warnStrong, fill: right ? Palette.accentSoft : Palette.warnSoft)
    }

    private func advance(override: Bool = false, aside: Bool = false, end: Bool = false) {
        Task {
            do {
                try await session.advance(override: override, setAside: aside)
                input = ""
                if end || session.current == nil { finish() }
                else { focused = session.introductions.isEmpty && session.options.isEmpty }
            } catch { self.error = error.localizedDescription }
        }
    }
}
