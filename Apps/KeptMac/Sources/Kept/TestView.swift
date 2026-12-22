import KeptCore
import KeptUI
import SwiftUI

struct TestView: View {
    let library: Library
    let title: String
    let cards: [Card]
    let vocabulary: Bool
    let completed: () -> Void
    let finish: () -> Void
    let study: ([Card]) -> Void
    @State private var bank = QuestionBank(cards: [])
    @State private var saving = false
    @State private var error: String?
    @State private var questions: [TestQuestion] = []
    @State private var answers: [CardID: String] = [:]
    @State private var started = ContinuousClock.now
    @State private var elapsed: Duration?
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            SessionHeader(title: title, mode: elapsed == nil ? "Test" : "Test result",
                          back: elapsed == nil ? "End test" : "Back to the set", finish: finish) {
                if elapsed == nil {
                    if compact { Text("Test").bold() }
                    Text("^[\(questions.count) questions](inflect: true)")
                    Button("Submit test", action: submit).buttonStyle(ActionStyle(primary: true))
                } else {
                    if compact { Text("Test result").font(.headline) }
                    Button("New test", action: restart).buttonStyle(ActionStyle())
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let elapsed {
                        results(elapsed)
                    } else {
                        Text("Answer in any order. The test does not change the Review schedule.")
                            .foregroundStyle(Palette.textSecondary)
                        ForEach(questions.enumerated(), id: \.element.id) { index, question in
                            panel(question, index: index)
                        }
                    }
                }
                .frame(maxWidth: 760).padding(.horizontal, compact ? 16 : 0).padding(.vertical, 28).frame(maxWidth: .infinity)
            }
            .id(elapsed != nil)
        }
        .background(Palette.inset.ignoresSafeArea()).onAppear(perform: restart)
        .disabled(saving).fileAlert($error)
    }

    private func submit() {
        let duration = started.duration(to: .now)
        saving = true
        Task {
            defer { saving = false }
            do {
                try await library.submitTest(bank, questions: questions, answers: answers)
                completed()
            } catch { self.error = error.localizedDescription }
            elapsed = duration
        }
    }

    private func restart() {
        bank = QuestionBank(cards: cards)
        questions = bank.test(cards: cards, vocabulary: vocabulary)
        answers = [:]
        elapsed = nil
        expanded = false
        started = .now
    }

    private func results(_ elapsed: Duration) -> some View {
        let missed = questions.filter { !$0.accepts(answers[$0.id] ?? "") }
        let score = questions.count - missed.count
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(score)").font(.system(size: 44, weight: .bold)).foregroundStyle(Palette.accentText)
                    Text("of \(questions.count) correct").font(compact ? .headline : .title2)
                    Spacer()
                    if !compact { studyMissed(missed) }
                }
                HStack {
                    ForEach(questions) { question in
                        Capsule().fill(question.accepts(answers[question.id] ?? "") ? Palette.accent : Palette.warnStrong)
                            .frame(height: 7)
                    }
                }
                Text("\(elapsed.formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))). The test did not change the Review schedule.")
                    .foregroundStyle(Palette.textSecondary)
                if compact { studyMissed(missed) }
            }
            .padding(compact ? 20 : 24).panel(radius: 18)
            if !missed.isEmpty {
                Text("Not correct  \(missed.count)").fontWeight(.semibold)
                rows(correct: false)
            }
            if score > 0 {
                Button(expanded ? "Hide correct answers (\(score))" : "Show correct answers (\(score))") { expanded.toggle() }
                    .foregroundStyle(Palette.accentText)
                if expanded { rows(correct: true) }
            }
        }
    }

    @ViewBuilder private func studyMissed(_ missed: [TestQuestion]) -> some View {
        if !missed.isEmpty {
            Button { study(missed.map(\.card)) } label: {
                Text("Study the ^[\(missed.count) missed cards](inflect: true)")
                    .frame(maxWidth: compact ? .infinity : nil, minHeight: compact ? 54 : nil)
            }.buttonStyle(ActionStyle(primary: true))
        }
    }

    private func rows(correct: Bool) -> some View {
        ForEach(questions.enumerated(), id: \.element.id) { index, question in
            if question.accepts(answers[question.id] ?? "") == correct {
                panel(question, index: index)
            }
        }
    }

    private func panel(_ question: TestQuestion, index: Int) -> some View {
        let answer = answers[question.id] ?? ""
        let item: (label: String, prompt: String, options: [String])
        switch question.kind {
        case .choice(let options): item = ("Choice", "Which term means “\(question.card.back)”?", options)
        case .trueFalse: item = ("True or false", question.claim ?? "", ["True", "False"])
        case .written: item = ("Written", "Write the term for “\(question.card.back)”.", [])
        case .example(let example): item = ("Example", example, [])
        }
        return VStack(alignment: .leading, spacing: 14) {
            Text("\(index + 1) of \(questions.count) - \(item.label)").foregroundStyle(Palette.textSecondary)
            Text(item.prompt).font(.system(size: 19, weight: .semibold))
            if elapsed != nil {
                Text("Your answer  \(answer.isEmpty ? "No answer" : answer)")
                    .foregroundStyle(question.accepts(answer) ? Palette.accentText : Palette.warnText)
                Text("Answer  \(question.answer)").fontWeight(.semibold)
                if case .trueFalse = question.kind { Text(question.card.back) }
            } else if item.options.isEmpty {
                TextField("Your answer", text: Binding(get: { answers[question.id] ?? "" }, set: { answers[question.id] = $0 }))
                    .textFieldStyle(.plain).padding(12).panel(radius: 9)
            } else {
                let stacked = if case .choice = question.kind { compact } else { false }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: stacked ? 1 : 2), spacing: 10) {
                    ForEach(item.options, id: \.self) { option in
                        Button { answers[question.id] = option } label: {
                            let selected = answer == option
                            Label(option, systemImage: selected ? "largecircle.fill.circle" : "circle")
                                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                                .panel(radius: 10, border: selected ? Palette.accent : Palette.border,
                                       fill: selected ? Palette.accentSoft : Palette.surface)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(24).panel(radius: 16)
    }
}
