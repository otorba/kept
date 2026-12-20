import KeptCore
import KeptUI
import SwiftUI

struct StudyGoals: View {
    let library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var original: ReviewSettings
    @State private var draft: ReviewSettings
    @State private var saving = false
    @State private var error: String?

    init(library: Library) {
        self.library = library
        _original = State(initialValue: library.settings)
        _draft = State(initialValue: library.settings)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Text("Study goals").font(.headline)
                Spacer()
                Button("Save goals") { save() }.buttonStyle(ActionStyle(primary: true)).keyboardShortcut(.defaultAction)
            }.header()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    goal("Daily goal", value: $draft.dailyReviewGoal, suggested: 10, maximum: Int.max) {
                        Text("^[\($0) reviews](inflect: true)")
                    }
                    goal("Weekly goal", value: $draft.weeklyDayGoal, suggested: 5, maximum: 7) {
                        Text("^[\($0) active days](inflect: true)")
                    }
                    Text("Each grade counts toward your daily goal. Reviews, practice, sorting and matches all count toward an active day. The week starts Monday at 4 am.").statCaption()
                    Text("Goals sync with your vault and leave Review limits unchanged.").statCaption()
                }.padding(20)
            }
        }
        .background(Palette.inset)
        #if os(macOS)
        .frame(width: 440, height: 410)
        #else
        .presentationDetents([.medium, .large])
        #endif
        .disabled(saving).interactiveDismissDisabled(saving).fileAlert($error)
    }

    private func goal(_ title: String, value: Binding<Int?>, suggested: Int, maximum: Int,
                      label: @escaping (Int) -> Text) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                value.wrappedValue = value.wrappedValue == nil ? suggested : nil
            } label: {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Image(systemName: value.wrappedValue == nil ? "circle" : "checkmark.circle.fill")
                        .foregroundStyle(Palette.accentText).font(.title3)
                }.frame(minHeight: compact ? 44 : 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(value.wrappedValue == nil ? "Off" : "On")
            if let count = value.wrappedValue {
                let setting = Binding(get: { value.wrappedValue ?? suggested }, set: { value.wrappedValue = $0 })
                Stepper(value: setting, in: 1...maximum) { label(count) }
            }
        }.statPanel()
    }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await library.update(draft, replacing: original)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
