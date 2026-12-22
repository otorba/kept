import KeptCore
import KeptUI
import SwiftUI

struct LibraryView: View {
    let library: Library
    let close: () -> Void
    private enum Page { case library, review, statistics, importing, vault }
    @State private var page = Page.library
    @State private var selection: Vault.Entry?
    @State private var editing = false
    @State private var editingReview = false
    @State private var addCards = false
    private enum Session {
        case sort(SortSession), summary(ReviewSummary)
        case cards(Flashcards), practice(Practice), match(Vault.Entry), test(Vault.Entry)
    }
    @State private var session: Session?
    @State private var query = ""
    @State private var searching = false
    @State private var maintenanceError: String?
    @State private var refreshError: String?
    @State private var celebration: Date?

    var body: some View {
        screen
            .overlay { if let celebration { Celebration(start: celebration) } }
            .task(id: celebration) {
                guard celebration != nil else { return }
                try? await Task.sleep(for: .seconds(Celebration.duration))
                if !Task.isCancelled { celebration = nil }
            }
    }

    private func celebrate() {
        StudyAudio.shared.play(.complete)
        celebration = .now
    }

    @ViewBuilder private var screen: some View {
        switch session {
        case .sort(let sort): SortView(session: sort) { session = nil }
        case .summary(let report):
            SummaryView(summary: report, after: library.reviewPlan().stats, done: { session = nil }) {
                session = .cards(Flashcards(library: library, title: "Review", cards: report.missed,
                                            vocabulary: report.vocabulary))
            }
        case .cards(let cards):
            FlashcardsView(session: cards) {
                if cards.current == nil { celebrate() }
                session = cards.current == nil ? cards.review.map(Session.summary) : nil
            }
        case .practice(let practice):
            PracticeView(session: practice) {
                if practice.current == nil { celebrate() }
                session = practice.current == nil ? practice.review.map(Session.summary) : nil
            }
        case .match(let entry): MatchView(library: library, entry: entry, completed: celebrate) { session = nil }
        case .test(let entry):
            TestView(library: library, title: entry.set.title, cards: library.activeCards(in: entry),
                     vocabulary: entry.set.kind == .vocabulary, completed: celebrate, finish: { session = nil }) { missed in
                session = .cards(Flashcards(library: library, title: entry.set.title, cards: missed,
                                            vocabulary: entry.vocabulary))
            }
        case nil:
            let browsing = !editing && !editingReview && (page == .library || page == .review || page == .statistics)
            TimelineView(.periodic(from: .now, by: 60)) { context in
                browser(library.reviewPlan(at: context.date))
            }
            .task(id: browsing) {
                guard browsing else { return }
                var lastFailure: String?
                while !Task.isCancelled {
                    do {
                        if try await library.refresh(), let id = selection?.id {
                            selection = library.entries.first { $0.id == id }
                        }
                        refreshError = nil
                        do {
                            try await library.maintain()
                            lastFailure = nil
                        } catch {
                            guard !Task.isCancelled else { return }
                            if lastFailure != error.localizedDescription {
                                lastFailure = error.localizedDescription
                                maintenanceError = lastFailure
                            }
                        }
                    } catch {
                        guard !Task.isCancelled else { return }
                        if !VaultSession.unavailable(error), refreshError != error.localizedDescription {
                            maintenanceError = error.localizedDescription
                        }
                        refreshError = error.localizedDescription
                    }
                    try? await Task.sleep(for: .seconds(4))
                }
            }
            .fileAlert($maintenanceError)
            .disabled(refreshError != nil)
            .safeAreaInset(edge: .top) {
                if let refreshError { ReconnectBanner(message: refreshError, close: close) }
            }
        }
    }

    private func startReview() {
        let plan = library.reviewPlan()
        guard !plan.cards.isEmpty else { return }
        let report = ReviewSummary(plan: plan, entries: library.entries)
        switch library.settings.questions {
        case .flashcards:
            session = .cards(Flashcards(library: library, title: "Review", cards: plan.cards,
                                        vocabulary: report.vocabulary, review: report))
        case .typing, .automatic:
            let mode: StudyMode = library.settings.questions == .typing ? .write : .learn
            session = .practice(Practice(library: library, cards: plan.cards, title: "Review",
                                         vocabulary: false, mode: mode, review: report))
        }
    }

    private func browser(_ plan: ReviewPlan) -> some View {
        let groups = Dictionary(grouping: library.entries, by: \.set.kind)
        #if os(iOS)
        return VStack(spacing: 0) {
            content(groups, plan: plan)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if !editing && selection == nil && page != .importing && !editingReview {
                HStack {
                    sidebarButton("Library", entry: nil)
                    sidebarButton("Review", entry: nil, page: .review)
                    sidebarButton("Statistics", entry: nil, page: .statistics)
                    sidebarButton("Settings", entry: nil, page: .vault)
                }
                .padding(5).frame(maxWidth: 390).panel(radius: 34)
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4).padding(.horizontal, 12)
            }
        }
        .background(Palette.inset.ignoresSafeArea())
        #else
        return HStack(spacing: 0) {
            sidebar(groups, plan: plan).disabled(editing || editingReview || page == .importing)
            Palette.border.frame(width: 1)
            content(groups, plan: plan)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .top) {
                    // Centered in the title bar strip, level with the window buttons.
                    HStack(spacing: 6) {
                        KeptMark(size: 18)
                        Text("Kept").bold()
                    }
                    .frame(height: 32).frame(maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea(edges: .top).allowsHitTesting(false)
                }
        }
        .background(Palette.window.ignoresSafeArea())
        #endif
    }

    @ViewBuilder private func content(_ groups: [SetKind: [Vault.Entry]], plan: ReviewPlan) -> some View {
        if editingReview {
            ReviewSettingsView(library: library) { editingReview = false }
        } else if page == .vault {
            #if os(macOS)
            VaultView(library: library, close: close)
            #else
            PhoneSettings(library: library, review: { editingReview = true }, showImport: { page = .importing }, close: close)
            #endif
        } else if page == .importing {
            ImportView(library: library) { entry, sort in
                page = compact && entry == nil ? .vault : .library
                selection = entry
                if sort, let entry { session = .sort(SortSession(library: library, entry: entry)) }
            }
        } else if page == .statistics {
            StatisticsView(library: library, today: plan.days[0]) { card, entry in
                session = .practice(Practice(library: library, cards: [card], title: entry.set.title,
                                             vocabulary: true, mode: .focus))
            }
        } else if page == .review {
            ReviewView(library: library, plan: plan, settings: { editingReview = true }, start: startReview)
        } else if editing {
            SetEditor(library: library, original: selection, addCards: addCards) { entry in
                selection = entry
                editing = false
                addCards = false
            }
        } else if let selection {
            SetView(library: library, entry: selection, due: plan.counts[selection.id, default: 0], back: { self.selection = nil }, study: { mode in
                switch mode {
                case .flashcards: session = .cards(Flashcards(library: library, entry: selection))
                case .study, .learn, .write, .spelling, .focus: session = .practice(Practice(library: library, entry: selection, mode: mode))
                case .test: session = .test(selection)
                case .match: session = .match(selection)
                }
            }) { add in
                addCards = add
                editing = true
            }
            .id(selection.id)
        } else {
            overview(groups, plan: plan)
        }
    }

    #if os(macOS)
    private func sidebar(_ groups: [SetKind: [Vault.Entry]], plan: ReviewPlan) -> some View {
        VStack(spacing: 18) {
            Button { selection = nil; page = .vault } label: {
                HStack(spacing: 10) {
                    Image(systemName: "folder").foregroundStyle(Palette.accentText)
                        .frame(width: 30, height: 30).background(Palette.accentSoft, in: .rect(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(library.vault.root.lastPathComponent).fontWeight(.semibold)
                        Text(library.vault.root.deletingLastPathComponent().path(percentEncoded: false))
                            .font(.system(size: 11)).foregroundStyle(Palette.textSecondary).truncationMode(.head)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .padding(8).panel(radius: 9)
            }
            .help("Vault settings")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    sidebarButton("Review", entry: nil, page: .review, count: plan.cards.count)
                    sidebarButton("Library", entry: nil)
                    sidebarButton("Statistics", entry: nil, page: .statistics)
                    ForEach(SetKind.allCases, id: \.self) { kind in
                        if let entries = groups[kind] {
                            Text(kind.rawValue.capitalized).font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.textSecondary).padding(.horizontal, 8).padding(.top, 16)
                            ForEach(entries) { entry in sidebarButton(entry.set.title, entry: entry, count: plan.counts[entry.id] ?? 0) }
                        }
                    }
                }
            }
            VStack(spacing: 2) {
                sidebarButton("Import", entry: nil, page: .importing)
                sidebarButton("Vault", entry: nil, page: .vault)
            }
        }
        // Start below the content header. A click on End session must not land on the vault button.
        .padding(.horizontal, 12).padding(.top, 52).padding(.bottom, 20)
        .frame(width: 232)
        .background(Palette.sidebar.ignoresSafeArea())
    }

    #endif

    private func sidebarButton(_ title: String, entry: Vault.Entry?, page destination: Page = .library, count: Int = 0) -> some View {
        let icon = switch destination {
        case .vault: compact ? "gearshape" : "folder"
        case .importing: "square.and.arrow.down"
        case .review: "clock"
        case .statistics: "chart.bar.xaxis"
        default: "square.3.layers.3d"
        }
        let selected = destination == page && entry?.id == selection?.id
        return Button {
            selection = entry
            page = destination
        } label: {
            #if os(iOS)
            VStack(spacing: 3) {
                Image(systemName: icon).font(.body)
                Text(title).font(.caption2.weight(.semibold))
            }
            .foregroundStyle(selected ? Palette.accentText : Palette.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(selected ? Palette.accentSoft : Color.clear, in: Capsule())
            .contentShape(Capsule())
            .accessibilityAddTraits(selected ? .isSelected : [])
            #else
            HStack(spacing: 8) {
                if entry == nil { Image(systemName: icon) }
                Text(title).lineLimit(1)
                if count > 0 {
                    Spacer()
                    Text("\(count)").font(.caption.bold()).foregroundStyle(Palette.warnText)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(Palette.warnSoft, in: Capsule())
                }
            }
            .fontWeight(selected ? .semibold : .medium)
            .foregroundStyle(selected ? Palette.accentText : Palette.textPrimary)
            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background(selected ? Palette.sidebarSelection : Color.clear, in: .rect(cornerRadius: 7))
            .contentShape(Rectangle())
            #endif
        }
    }

    private func overview(_ groups: [SetKind: [Vault.Entry]], plan: ReviewPlan) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if compact && !searching {
                    Button(library.vault.root.lastPathComponent, systemImage: "folder") { page = .vault }
                        .buttonStyle(ActionStyle()).lineLimit(1)
                    Spacer(minLength: 0)
                    Button("Search sets and cards", systemImage: "magnifyingglass") { searching = true }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(Rectangle())
                } else {
                    if !compact { Text("Library").font(.headline); Spacer() }
                    HStack {
                        Image(systemName: "magnifyingglass")
                        TextField("Search sets and cards", text: $query).textFieldStyle(.plain)
                        if !query.isEmpty || compact {
                            Button("Clear", systemImage: "xmark.circle.fill") {
                                query = ""
                                searching = false
                            }.labelStyle(.iconOnly)
                        }
                    }
                    .foregroundStyle(Palette.textSecondary)
                    .padding(.horizontal, 10).frame(maxWidth: compact ? .infinity : 260, minHeight: compact ? 44 : 32).panel(radius: 8)
                }
                #if os(macOS)
                Button("Import", systemImage: "square.and.arrow.down") { page = .importing }
                    .buttonStyle(ActionStyle())
                #endif
                Button("New set", systemImage: "plus") { editing = true }
                    #if os(iOS)
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    .foregroundStyle(.white).background(Palette.accent, in: Circle())
                    #else
                    .buttonStyle(ActionStyle(primary: true))
                    #endif
                    .keyboardShortcut("n")
            }
            .header()
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 16 : 28) {
                    if compact { Text("Library").font(.largeTitle.bold()) }
                    if query.isEmpty {
                        if !plan.cards.isEmpty {
                            banner("Open Review", icon: "clock",
                                   title: "^[\(plan.cards.count) cards](inflect: true) ready for review",
                                   detail: "From ^[\(plan.counts.count) sets](inflect: true)", primary: true) {
                                page = .review
                            }
                        }
                        ForEach(library.entries) { entry in
                            if library.settings.sorting.contains(entry.id) {
                                let sorted = entry.set.cards.count { library.progress.placements[$0.id] != nil }
                                if sorted < entry.set.cards.count {
                                    banner("Continue", icon: "archivebox", title: "Continue to sort",
                                           detail: "\(entry.set.title). \(sorted) of \(entry.set.cards.count) sorted.") {
                                        selection = entry
                                        session = .sort(SortSession(library: library, entry: entry))
                                    }
                                }
                            }
                        }
                    }
                    ForEach(SetKind.allCases, id: \.self) { kind in
                        let results = groups[kind]?.filter { $0.matches(query) } ?? []
                        if !results.isEmpty {
                            VStack(spacing: compact ? 8 : 14) {
                                HStack {
                                    Text(kind.rawValue.capitalized).fontWeight(.semibold)
                                    Text(results.count == 1 ? "1 set" : "\(results.count) sets")
                                        .foregroundStyle(Palette.textSecondary)
                                    Spacer()
                                    if !compact { StrengthLegend() }
                                }
                                if compact {
                                    VStack(spacing: 0) {
                                        ForEach(results) { entry in
                                            if entry.id != results.first?.id { Divider().padding(.leading, 16) }
                                            setRow(entry, due: plan.counts[entry.id, default: 0])
                                        }
                                    }.panel(radius: 18)
                                } else {
                                    grid(results, plan: plan, showNew: kind == .general && query.isEmpty)
                                }
                            }
                        }
                    }
                    if groups[.general] == nil && query.isEmpty && (!compact || groups.isEmpty) { grid([], plan: plan, showNew: true) }
                }
                .padding(.horizontal, compact ? 16 : 32).padding(.vertical, 22).frame(maxWidth: 1080)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func banner(_ label: String, icon: String, title: LocalizedStringKey,
                        detail: LocalizedStringKey, primary: Bool = false, action: @escaping () -> Void) -> some View {
        let content = HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(primary ? Palette.warnText : Palette.accentText)
                .frame(width: 44, height: 44)
                .background(primary ? Palette.warnSoft : Palette.accentSoft, in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(compact ? .subheadline : .body).foregroundStyle(Palette.textSecondary)
            }
            Spacer(minLength: 0)
            if compact {
                Image(systemName: "chevron.right").foregroundStyle(Palette.textSecondary)
            } else {
                Button(label, action: action).buttonStyle(ActionStyle(primary: primary))
            }
        }
        .multilineTextAlignment(.leading).padding(compact ? 14 : 18).panel(radius: compact ? 18 : 14)
        return Group {
            if compact {
                Button(action: action) { content }
                    .accessibilityLabel(Text("\(label), \(Text(title)), \(Text(detail))"))
            } else { content }
        }
    }

    private func setRow(_ entry: Vault.Entry, due: Int) -> some View {
        let stats = library.stats(for: entry, at: .now)
        return Button { selection = entry } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.set.title).font(.body.weight(.semibold))
                    HStack {
                        StrengthBar(stats: stats).frame(maxWidth: 120)
                        Text("^[\(stats.active) cards](inflect: true)").font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                if due > 0 {
                    Text("\(due) due").font(.footnote.bold()).foregroundStyle(Palette.warnText)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Palette.warnSoft, in: Capsule())
                } else {
                    Image(systemName: "chevron.right").foregroundStyle(Palette.textSecondary)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
        }
    }

    private func grid(_ entries: [Vault.Entry], plan: ReviewPlan, showNew: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
            ForEach(entries) { entry in
                let stats = library.stats(for: entry, at: .now)
                Button { selection = entry } label: {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.set.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.textPrimary).lineLimit(1)
                            Text(stats.active == 1 ? "1 card" : "\(stats.active) cards")
                        }
                        StrengthBar(stats: stats)
                        if library.settings.included.contains(entry.id) {
                            HStack {
                                Text("\(plan.counts[entry.id] ?? 0) due").foregroundStyle(Palette.warnText)
                                Spacer()
                                Text("In Review").foregroundStyle(Palette.accentText)
                                    .padding(.horizontal, 8).background(Palette.accentSoft, in: Capsule())
                            }
                        } else if let last = stats.lastStudy {
                            Text("Studied \(last.formatted(.relative(presentation: .named)))").lineLimit(1)
                        } else {
                            Text("Not started")
                        }
                    }
                    .font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                    .padding(16).frame(height: 120).panel()
                }
            }
            if showNew {
                Button { editing = true } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "plus").font(.system(size: 17))
                        Text("New set").fontWeight(.medium)
                    }
                    .foregroundStyle(Palette.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .contentShape(Rectangle())
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.muted, style: .init(dash: [5, 4])))
                }
            }
        }
    }
}
