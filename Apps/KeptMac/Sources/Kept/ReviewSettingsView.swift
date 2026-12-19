import KeptCore
import KeptUI
import SwiftUI

struct ReviewSettingsView: View {
    let library: Library
    let done: () -> Void
    @State private var draft: ReviewSettings
    @State private var saving = false
    @State private var error: String?

    init(library: Library, done: @escaping () -> Void) {
        self.library = library
        self.done = done
        _draft = State(initialValue: library.settings)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Review   /   Settings").fontWeight(.semibold)
                Spacer()
                if !compact { Text("Saved in the vault").foregroundStyle(Palette.textSecondary) }
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Done", action: save).buttonStyle(ActionStyle(primary: true))
            }.header()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    section("Daily limits") {
                        Stepper("Reviews each day   \(draft.reviews)", value: $draft.reviews, in: 0...Int.max)
                        Stepper("New cards each day   \(draft.newCards)", value: $draft.newCards, in: 0...Int.max)
                    }
                    section("Memory target") {
                        Picker("Memory target", selection: $draft.target) {
                            ForEach([85, 90, 95], id: \.self) { Text("\($0)%").tag($0) }
                        }.labelsHidden().pickerStyle(.segmented)
                        Text("A higher target gives you more reviews each day.").foregroundStyle(Palette.textSecondary)
                    }
                    section("Session") {
                        Picker("Order", selection: $draft.mixed) {
                            Text("Sets are mixed").tag(true)
                            Text("Set by set").tag(false)
                        }
                        Picker("Questions", selection: $draft.questions) {
                            ForEach(ReviewSettings.Questions.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                        }
                        Text("Automatic introduces new words, then asks you to type them. Mastered words use examples when available.").foregroundStyle(Palette.textSecondary)
                    }
                    section("Sets in Review") {
                        ForEach(library.entries) { entry in
                            Toggle(entry.set.title, isOn: Binding(get: { draft.included.contains(entry.id) },
                                                                  set: { draft.include(entry.id, $0) }))
                        }
                    }
                    section("Reminder") {
                        HStack {
                            Toggle("Daily reminder", isOn: $draft.reminder)
                            DatePicker("Time", selection: Binding(get: {
                                Calendar.current.date(bySettingHour: draft.minuteOfDay / 60,
                                                      minute: draft.minuteOfDay % 60, second: 0, of: .now)!
                            }, set: { date in
                                draft.minuteOfDay = Calendar.current.component(.hour, from: date) * 60
                                    + Calendar.current.component(.minute, from: date)
                            }), displayedComponents: .hourAndMinute).labelsHidden().disabled(!draft.reminder)
                        }
                        Text("One notification each day, only when cards are ready.").foregroundStyle(Palette.textSecondary)
                    }
                    section("Set-aside cards") {
                        Toggle("Check each card one time after 6 months", isOn: $draft.bringsBack)
                        Text("A correct answer removes the card from study. A wrong answer puts it back in Learning.")
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
                .padding(compact ? 16 : 32).frame(maxWidth: 920)
            }
        }
        .disabled(saving).fileAlert($error)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).fontWeight(.semibold)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20).panel()
    }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            do {
                if draft.reminder { try await Reminders.authorize() }
                try await library.update(draft)
                done()
            } catch { self.error = error.localizedDescription }
        }
    }
}
