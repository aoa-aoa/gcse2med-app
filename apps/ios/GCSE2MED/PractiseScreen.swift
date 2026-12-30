import SwiftUI

/// Practise: drop-down menus for each subject. Flashcards, questions, and
/// the resources (summary sheets, past papers, spec checklist).
struct PractiseView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    enum Section: String { case flashcards, questions, resources }

    @State private var section: Section = .flashcards
    @State private var openSubject: SubjectID?
    @State private var openTopic: String?
    /// The spec point showing Start and Browse.
    @State private var openItem: String?
    @State private var cards: [SubjectID: [PathTopic]] = [:]
    @State private var questionTopics: [SubjectID: [PathTopic]] = [:]
    @State private var usage = Usage.today()

    private var mine: [SubjectID] {
        let picked = auth.profile?.subjectIDs ?? []
        return picked.isEmpty ? SubjectID.allCases : picked
    }

    var body: some View {
        Screen {
            Txt("Practise", .title)
            Segmented(options: [(Section.flashcards.rawValue, "Flashcards"), (Section.questions.rawValue, "Questions"), (Section.resources.rawValue, "Resources")],
                      selection: Binding(get: { section.rawValue }, set: { pick(Section(rawValue: $0) ?? .flashcards) }), track: Palette.tileStrong)
            switch section {
            case .flashcards: flashcards
            case .questions: questions
            case .resources: ResourcesList()
            }
            if !auth.fullAccess && section != .resources { freeLeft }
        }
        .onAppear { usage = Usage.today() }
        .onChange(of: auth.profile) { _, _ in
            // A different board or tier means different topics.
            cards = [:]
            questionTopics = [:]
            openSubject = nil
        }
        .onChange(of: router.fullScreen) { _, now in
            usage = Usage.today()
            guard now == nil, let s = openSubject else { return }
            Task { try? await Task.sleep(for: .seconds(1)); await load(s) }
        }
    }

    private func pick(_ s: Section) {
        section = s
        openSubject = nil
        openTopic = nil
        openItem = nil
    }

    private func toggle(_ s: SubjectID) {
        openTopic = nil
        openItem = nil
        openSubject = openSubject == s ? nil : s
        if openSubject == s { Task { await load(s) } }
    }

    private func load(_ s: SubjectID) async {
        if section == .flashcards {
            cards[s] = await SpecPathData.build(subject: s, profile: auth.profile, userID: auth.userID)
        } else {
            questionTopics[s] = await SpecPathData.questions(subject: s, profile: auth.profile, userID: auth.userID)
        }
    }

    // MARK: Flashcards

    @ViewBuilder private var flashcards: some View {
        let subjects = SubjectID.cardSubjects.filter(mine.contains)
        ForEach(subjects) { s in
            let topics = cards[s]
            let due = (topics ?? []).reduce(0) { $0 + $1.due }
            DropCard(subject: s, detail: due > 0 ? "\(due) due" : nil, open: openSubject == s, onToggle: { toggle(s) }) {
                if let topics {
                    quickStarts(s, due: due)
                    ForEach(topics) { t in cardTopic(s, t) }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, Space.lg)
                }
            }
        }
        if subjects.isEmpty {
            EmptyState(icon: "rectangle.on.rectangle", title: "Flashcards are for the sciences", action: "Add a science") { router.open(.settings) }
        }
    }

    private func quickStarts(_ s: SubjectID, due: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                Chip(label: "Mix", selected: true, icon: "shuffle") { router.open(.flashcards(s)) }
                if due > 0 { Chip(label: "Due") { router.open(.flashcards(s, due: true)) } }
                Chip(label: "High-yield") { router.open(.flashcards(s, filter: "hy")) }
                Chip(label: "Calculations") { router.open(.flashcards(s, filter: "ma")) }
                Chip(label: "Practicals") { router.open(.flashcards(s, filter: "rp")) }
                Chip(label: "Long answers") { router.open(.flashcards(s, filter: "long")) }
            }
            .padding(.horizontal, Space.md)
        }
        .padding(.horizontal, -Space.md)
        .padding(.bottom, Space.sm)
    }

    private func cardTopic(_ s: SubjectID, _ t: PathTopic) -> some View {
        let color = Palette.subject(s)
        return DropTopic(title: t.title, progress: t.progress, color: color, open: openTopic == t.id, onToggle: { openTopic = openTopic == t.id ? nil : t.id; openItem = nil }) {
            if t.nodes.count > 1, let key = t.key {
                item("Whole topic", id: "all-\(t.id)", detail: "\(t.total)", strong: true,
                     start: .flashcards(s, topic: key), browse: .browseCards(s, topic: key))
            }
            ForEach(t.nodes) { n in
                item(n.title, id: n.id, detail: "\(n.total)", progress: n.progress, color: color, start: n.route(s), browse: n.browse(s))
            }
        }
    }

    /// A row that opens to "Start" and "Browse". One is open at a time.
    private func item(_ title: String, id: String, detail: String? = nil, progress: Double? = nil, color: Color = Palette.blue,
                      strong: Bool = false, unit: String = "flashcards", start: Route, browse: Route) -> some View {
        DropItem(title: title, detail: detail, progress: progress, color: color, strong: strong, unit: unit, open: openItem == id,
                 onToggle: { openItem = openItem == id ? nil : id },
                 onStart: { router.open(start) }, onBrowse: { router.open(browse) })
    }

    // MARK: Questions

    @ViewBuilder private var questions: some View {
        ForEach(SubjectID.questionSubjects.filter(mine.contains)) { s in
            DropCard(subject: s, open: openSubject == s, onToggle: { toggle(s) }) {
                if let topics = questionTopics[s] {
                    item("All topics", id: "mixed-\(s.rawValue)", strong: true, unit: "questions", start: .questions(s), browse: .browseQuestions(s))
                    ForEach(topics.flatMap(\.nodes)) { n in
                        Rule()
                        item(n.title, id: n.id, detail: "\(n.total)", progress: n.progress, color: Palette.subject(s), unit: "questions",
                             start: .questions(s, topic: n.title), browse: .browseQuestions(s, topic: n.title))
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, Space.lg)
                }
            }
        }
        CardBox(padding: Space.md, spacing: 0) {
            RowView(glyph: .mistakes, title: "Mistake bank") { router.open(.mistakes) }
        }
    }

    // MARK: Free plan

    private var freeLeft: some View {
        let left = section == .flashcards ? max(0, Usage.freeCards - usage.cards) : max(0, Usage.freeQuestions - usage.questions)
        return Button { router.open(.plans) } label: {
            HStack {
                Txt("\(left) free \(section == .flashcards ? "cards" : "questions") left today", .small, color: Palette.slate)
                Spacer()
                Text(verbatim: "Go unlimited").font(TextStyle.small.font.weight(.semibold)).foregroundStyle(Palette.blue)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - Resources

/// Summary sheets, the past paper tracker and the spec checklists.
struct ResourcesList: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var papers = PaperStore.shared

    var body: some View {
        let picked = auth.profile?.subjectIDs ?? []
        let sciences = SubjectID.cardSubjects.filter { picked.isEmpty || picked.contains($0) }
        CardBox(spacing: 0) {
            RowView(glyph: .papers, title: "Past paper tracker", onPress: { router.open(.papers) }) {
                HStack(spacing: Space.xs) {
                    if !papers.papers.isEmpty { Txt("\(papers.papers.count) logged", .small, color: Palette.slate) }
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.slate)
                }
            }
        }
        .task { if let uid = auth.userID { await papers.open(uid) } }
        if !sciences.isEmpty {
            group("Summary sheets") {
                ForEach(Array(sciences.enumerated()), id: \.element) { i, s in
                    if i > 0 { Rule() }
                    if SummarySheets.set(s, board: auth.profile?.board(for: s) ?? .aqa) != nil {
                        RowView(subject: s, title: s.name) { router.open(.sheets(s)) }
                    } else {
                        RowView(subject: s, title: s.name) { Tag(label: "Coming soon", tone: .highlight) }
                    }
                }
            }
            group("Spec checklist") {
                ForEach(Array(sciences.enumerated()), id: \.element) { i, s in
                    if i > 0 { Rule() }
                    RowView(subject: s, title: s.name) { router.open(.checklist(s)) }
                }
            }
        }
    }

    private func group<Rows: View>(_ title: String, @ViewBuilder rows: @escaping () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle(title: title)
            CardBox(spacing: 0) { rows() }
        }
    }
}
