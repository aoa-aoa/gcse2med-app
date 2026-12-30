import SwiftUI

// The spec path: the student's specification, point by point, as a winding
// dotted path. Each stop is a spec point (AQA 4.1.1.4, OCR C1.2, Edexcel
// topic parts) linked to the flashcards that teach it, so the path fills in
// as they learn those cards. Tap a stop to study it or do a brain dump.

struct PathNode: Identifiable, Hashable {
    enum Kind: Hashable { case chapter(topic: String, chapter: Int), cardTopic(String), questionTopic(String) }

    var id: String
    var kind: Kind
    var code: String
    var title: String
    var sectionCode: String?
    var sectionTitle: String?
    var total: Int
    var seen: Int
    var secure: Int
    var due: Int
    /// For question topics: 0–1 accuracy.
    var accuracy: Double?

    var progress: Double {
        if let accuracy { return accuracy }
        return total == 0 ? 0 : Double(secure) / Double(total)
    }
    var done: Bool { progress >= 0.8 }
    var started: Bool { seen > 0 || (accuracy ?? 0) > 0 }
}

struct PathTopic: Identifiable {
    var id: String
    var title: String
    var spec: String
    /// The flashcard topic it stands for, if there is one.
    var key: String? = nil
    var nodes: [PathNode]
}

@MainActor
enum SpecPathData {
    /// Builds the path for one subject from the content and the student's card progress.
    static func build(subject: SubjectID, profile: Profile?, userID: String?) async -> [PathTopic] {
        let content = ContentStore.shared
        let board = profile?.board(for: subject) ?? .aqa
        let triple = profile?.isTriple == true
        if subject.hasCards {
            guard let cards = try? await content.cards(subject, profile: profile) else { return [] }
            let topics = (try? await content.flashcardTopics(subject, board: board)) ?? []
            let chapters = await content.chapters(subject, board: board)
            var states: [String: CardState] = [:]
            if let userID { states = await Practice.loadCardStates(userID: userID, subject: subject) }

            func stats(_ list: [Flashcard]) -> (seen: Int, secure: Int, due: Int) {
                (list.filter { states[$0.id] != nil }.count,
                 list.filter { (states[$0.id]?.box ?? 0) >= 3 }.count,
                 list.filter { states[$0.id]?.isDue == true }.count)
            }

            var out: [PathTopic] = []
            for t in topics {
                let topicCards = cards.filter { ContentStore.displayTopic($0, triple: triple) == t.key }
                guard !topicCards.isEmpty else { continue }
                var nodes: [PathNode] = []
                let topicChapters = chapters.filter { $0.topic == t.key }
                if topicChapters.isEmpty {
                    let s = stats(topicCards)
                    nodes.append(PathNode(id: "t-\(t.key)", kind: .cardTopic(t.key), code: t.spec, title: t.title, total: topicCards.count, seen: s.seen, secure: s.secure, due: s.due))
                } else {
                    // Cards moved into this topic for Combined students keep their own chapters.
                    let movedIn = topicCards.filter { $0.topic != t.key }
                    for c in topicChapters {
                        let list = topicCards.filter { $0.topic == t.key && $0.chapter == c.chapter }
                        guard !list.isEmpty else { continue }
                        let s = stats(list)
                        nodes.append(PathNode(id: c.id, kind: .chapter(topic: t.key, chapter: c.chapter), code: c.specCode, title: c.title, sectionCode: c.sectionCode, sectionTitle: c.sectionTitle, total: list.count, seen: s.seen, secure: s.secure, due: s.due))
                    }
                    if !movedIn.isEmpty {
                        let s = stats(movedIn)
                        nodes.append(PathNode(id: "moved-\(t.key)", kind: .cardTopic(t.key), code: t.spec, title: "Also in this topic", total: movedIn.count, seen: s.seen, secure: s.secure, due: s.due))
                    }
                }
                if !nodes.isEmpty { out.append(PathTopic(id: t.id, title: t.title, spec: t.spec, key: t.key, nodes: nodes)) }
            }
            return out
        }
        return await questions(subject: subject, profile: profile, userID: userID)
    }

    /// The exam-question topics of one subject, with how well each is going.
    static func questions(subject: SubjectID, profile: Profile?, userID: String?) async -> [PathTopic] {
        let content = ContentStore.shared
        if subject.hasQuestions {
            let topicNames = (try? await content.questionTopics(subject)) ?? []
            let questions = (try? await content.questions(subject, profile: profile)) ?? []
            var status: [String: TopicStatus] = [:]
            if let userID {
                let rows: [TopicStatus] = (try? await API.shared.from("topic_status").select("*").eq("user_id", userID).eq("subject", subject.rawValue).fetch()) ?? []
                status = Dictionary(rows.map { ($0.topic, $0) }, uniquingKeysWith: { a, _ in a })
            }
            let nodes = topicNames.enumerated().compactMap { i, name -> PathNode? in
                let count = questions.filter { $0.topic == name }.count
                guard count > 0 else { return nil }
                let st = status[name]
                return PathNode(id: "q-\(name)", kind: .questionTopic(name), code: "\(i + 1)", title: name, total: count,
                                seen: st?.attempts.int ?? 0, secure: st?.correct.int ?? 0, due: 0,
                                accuracy: (st?.attempts.value ?? 0) > 0 ? (st?.accuracyPct?.value ?? 0) / 100 : 0)
            }
            return nodes.isEmpty ? [] : [PathTopic(id: "q-\(subject.rawValue)", title: "\(subject.name) topics", spec: "", nodes: nodes)]
        }
        return []
    }
}

// MARK: - The path, as its own screen (opened from Progress)

struct SpecPathScreen: View {
    let subject: SubjectID
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var topics: [PathTopic]?
    @State private var open: OpenPoint?

    struct OpenPoint: Identifiable {
        var node: PathNode
        var topic: PathTopic
        var id: String { node.id }
    }

    var body: some View {
        Screen(onRefresh: load) {
            Header(title: "\(subject.name) spec path") {
                Txt(auth.profile?.board(for: subject).name ?? "", .small, color: Palette.slate)
            }
            if let topics {
                if topics.isEmpty {
                    EmptyState(icon: "map", title: "No path yet", message: subject == .english ? "English is lessons only for now." : "Connect to the internet once to download it.")
                } else {
                    SpecPathView(subject: subject, topics: topics) { node, topic in open = OpenPoint(node: node, topic: topic) }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, Space.xxl)
            }
        }
        .task { if topics == nil { await load() } }
        .onChange(of: router.fullScreen) { _, now in
            if now == nil { Task { try? await Task.sleep(for: .seconds(1)); await load() } }
        }
        .sheet(item: $open) { point in
            SpecPointSheet(subject: subject, node: point.node, topic: point.topic, onStudy: { start(point.node.route(subject)) }, onBrainDump: brainDump(point.node))
        }
    }

    private func load() async {
        topics = await SpecPathData.build(subject: subject, profile: auth.profile, userID: auth.userID)
    }

    /// Lets the sheet close before the round covers the screen.
    private func start(_ route: Route) {
        open = nil
        Task { try? await Task.sleep(for: .milliseconds(400)); router.open(route) }
    }

    /// Brain dumps work on spec points that have their own flashcards.
    private func brainDump(_ node: PathNode) -> (() -> Void)? {
        guard case let .chapter(topic, chapter) = node.kind else { return nil }
        return { start(.brainDump(subject, topic: topic, chapter: chapter)) }
    }
}

extension PathNode {
    /// The round that teaches this point.
    /// The same cards or questions, to read through.
    func browse(_ subject: SubjectID) -> Route {
        switch kind {
        case let .chapter(topic, chapter): .browseCards(subject, topic: topic, chapter: chapter)
        case let .cardTopic(topic): .browseCards(subject, topic: topic)
        case let .questionTopic(topic): .browseQuestions(subject, topic: topic)
        }
    }

    func route(_ subject: SubjectID) -> Route {
        switch kind {
        case let .chapter(topic, chapter): .flashcards(subject, topic: topic, chapter: chapter)
        case let .cardTopic(topic): .flashcards(subject, topic: topic)
        case let .questionTopic(topic): .questions(subject, topic: topic)
        }
    }
}

extension PathTopic {
    var total: Int { nodes.reduce(0) { $0 + $1.total } }
    var due: Int { nodes.reduce(0) { $0 + $1.due } }
    /// How much is secure, 0 to 1.
    var progress: Double {
        if nodes.allSatisfy({ $0.accuracy != nil }) { return nodes.map(\.progress).reduce(0, +) / Double(max(1, nodes.count)) }
        return Double(nodes.reduce(0) { $0 + $1.secure }) / Double(max(1, total))
    }
}

// MARK: - Drawing the path

struct SpecPathView: View {
    let subject: SubjectID
    let topics: [PathTopic]
    let onOpen: (PathNode, PathTopic) -> Void

    var body: some View {
        let next = topics.flatMap(\.nodes).first { !$0.done }
        VStack(spacing: 0) {
            ForEach(Array(topics.enumerated()), id: \.element.id) { i, topic in
                if i > 0 { DottedStem().frame(height: 28) }
                TopicBanner(subject: subject, topic: topic)
                DottedStem().frame(height: 20)
                PathBlock(subject: subject, nodes: topic.nodes, nextID: next?.id) { node in onOpen(node, topic) }
            }
        }
    }
}

private struct TopicBanner: View {
    let subject: SubjectID
    let topic: PathTopic

    var body: some View {
        let total = topic.nodes.reduce(0) { $0 + $1.total }
        let secure = topic.nodes.reduce(0) { $0 + $1.secure }
        let pct = topic.nodes.allSatisfy { $0.accuracy != nil }
            ? topic.nodes.map(\.progress).reduce(0, +) / Double(max(1, topic.nodes.count))
            : Double(secure) / Double(max(1, total))
        HStack(spacing: Space.sm) {
            BrandIcon(subject: subject, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                if !topic.spec.isEmpty { Txt(topic.spec, .caption, color: Palette.blue) }
                Txt(topic.title, .heading, lines: 2)
                ProgressBar(value: pct, color: Palette.subject(subject), height: 6).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Txt("\(Int((pct * 100).rounded()))%", .bodyStrong, color: Palette.slate)
        }
        .padding(Space.md)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .cardShadow()
    }
}

/// A short dotted line joining one topic to the next.
private struct DottedStem: View {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            p.move(to: CGPoint(x: size.width / 2, y: 0))
            p.addLine(to: CGPoint(x: size.width / 2, y: size.height))
            ctx.stroke(p, with: .color(Palette.mistStrong), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.5, 9]))
        }
    }
}

/// One topic's spec points, zig-zagging down a dotted path.
private struct PathBlock: View {
    let subject: SubjectID
    let nodes: [PathNode]
    let nextID: String?
    let onTap: (PathNode) -> Void

    private static let rowHeight: CGFloat = 132
    private static let pattern: [CGFloat] = [0.5, 0.76, 0.5, 0.24]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let points = nodes.indices.map { i in CGPoint(x: w * Self.pattern[i % Self.pattern.count], y: Self.rowHeight * (CGFloat(i) + 0.36)) }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    guard points.count > 1 else { return }
                    var path = Path()
                    path.move(to: CGPoint(x: w / 2, y: 0))
                    path.addLine(to: points[0])
                    for i in 1..<points.count {
                        let a = points[i - 1], b = points[i]
                        path.addCurve(to: b, control1: CGPoint(x: a.x, y: a.y + Self.rowHeight * 0.55), control2: CGPoint(x: b.x, y: b.y - Self.rowHeight * 0.55))
                    }
                    ctx.stroke(path, with: .color(Palette.mistStrong), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.5, 9]))
                    // The part already travelled, in the subject's colour.
                    var travelled = Path()
                    travelled.move(to: points[0])
                    var reached = 0
                    for i in 1..<points.count where nodes[i - 1].done {
                        let a = points[i - 1], b = points[i]
                        travelled.addCurve(to: b, control1: CGPoint(x: a.x, y: a.y + Self.rowHeight * 0.55), control2: CGPoint(x: b.x, y: b.y - Self.rowHeight * 0.55))
                        reached = i
                    }
                    if reached > 0 {
                        ctx.stroke(travelled, with: .color(Palette.subject(subject).opacity(0.7)), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.5, 9]))
                    }
                }
                ForEach(Array(nodes.enumerated()), id: \.element.id) { i, node in
                    NodeView(subject: subject, node: node, isNext: node.id == nextID, labelLeading: Self.pattern[i % Self.pattern.count] > 0.6) { onTap(node) }
                        .position(x: points[i].x, y: points[i].y + 22)
                }
            }
        }
        .frame(height: Self.rowHeight * CGFloat(nodes.count))
    }
}

private struct NodeView: View {
    let subject: SubjectID
    let node: PathNode
    let isNext: Bool
    let labelLeading: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                ZStack {
                    if isNext {
                        Circle().fill(Palette.highlight.opacity(0.45)).frame(width: 86, height: 86)
                    }
                    if node.done {
                        Circle().fill(Palette.subject(subject))
                        Image(systemName: "checkmark").font(.system(size: 24, weight: .heavy)).foregroundStyle(Palette.white)
                    } else if isNext {
                        Circle().fill(Palette.blue)
                        ProgressRing(value: node.progress, size: 64, color: Palette.highlight, track: Palette.white.opacity(0.25), line: 5) {
                            Text(verbatim: node.code).font(.system(size: node.code.count > 6 ? 10 : 12, weight: .bold)).foregroundStyle(Palette.white).minimumScaleFactor(0.7).lineLimit(1).padding(.horizontal, 6)
                        }
                    } else {
                        Circle().fill(node.started ? Palette.card : Palette.tile)
                        ProgressRing(value: node.progress, size: 64, color: Palette.subject(subject), track: node.started ? Palette.mist : .clear, line: 5) {
                            Text(verbatim: node.code).font(.system(size: node.code.count > 6 ? 10 : 12, weight: .bold)).foregroundStyle(node.started ? Palette.ink : Palette.slate).minimumScaleFactor(0.7).lineLimit(1).padding(.horizontal, 6)
                        }
                    }
                }
                .frame(width: 64, height: 64)
                .shadow(color: Palette.ink.opacity(node.started || isNext ? 0.12 : 0), radius: 8, y: 4)
                Text(verbatim: node.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: 150)
                if isNext {
                    Text(verbatim: node.started ? "Keep going" : "Start here")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Palette.highlight, in: Capsule())
                }
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(node.code) \(node.title). \(node.done ? "Secure" : "\(Int((node.progress * 100).rounded())) percent")")
    }
}

// MARK: - One spec point

struct SpecPointSheet: View {
    let subject: SubjectID
    let node: PathNode
    let topic: PathTopic
    let onStudy: () -> Void
    let onBrainDump: (() -> Void)?

    var body: some View {
        let last = BrainDumpView.lastScore(id: node.id)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Txt("\(subject.name) · \(topic.title)", .small, color: Palette.slate)
                        Txt(node.code, .caption, color: Palette.blue)
                        Txt(node.title, .title)
                        if let section = node.sectionTitle, let code = node.sectionCode {
                            Txt("In \(code) \(section)", .small, color: Palette.slate)
                        }
                    }
                    Spacer()
                    ProgressRing(value: node.progress, size: 64, color: Palette.subject(subject), line: 6) {
                        Text(verbatim: "\(Int((node.progress * 100).rounded()))%").font(.system(size: 15, weight: .bold))
                    }
                }
                HStack(spacing: Space.xs) {
                    statBox("\(node.total)", node.accuracy == nil ? "cards" : "questions")
                    statBox("\(node.seen)", node.accuracy == nil ? "seen" : "answered")
                    statBox(node.accuracy == nil ? "\(node.secure)" : "\(node.secure)", node.accuracy == nil ? "secure" : "right")
                    if node.due > 0 { statBox("\(node.due)", "due") }
                }
                if let last {
                    CardBox(tone: .soft) {
                        Txt("Last brain dump: \(last.got) of \(last.of) key ideas", .bodyStrong)
                        Txt(Dates.relativeDay(last.at), .small, color: Palette.slate)
                    }
                }
            }
            .padding(Space.lg)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Space.xs) {
                AppButton(node.accuracy == nil ? "Flashcards" : "Questions", action: onStudy)
                if let onBrainDump {
                    AppButton("Brain dump", tone: .secondary, icon: "brain.head.profile", action: onBrainDump)
                }
            }
            .padding(.horizontal, Space.lg)
            .padding(.bottom, Space.md)
            .background(Palette.paper)
        }
        .background(Palette.paper.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func statBox(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Txt(value, .heading, align: .center)
            Txt(label, .caption, color: Palette.slate, align: .center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.sm)
        .background(Palette.tile, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
    }
}

// MARK: - Brain dump (the feature other revision apps don't have)

/// Free recall, checked. The student writes everything they remember about
/// one spec point; the app compares it with the key ideas in that spec
/// point's flashcards and shows what they covered and what they missed.
/// Writing from memory is one of the best ways to revise, and this is the
/// only place it gets marked straight away.
struct BrainDumpView: View {
    let subject: SubjectID
    let topic: String
    let chapter: Int

    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var info: FlashcardChapter?
    @State private var terms: [KeyTerm] = []
    @State private var text = ""
    @State private var result: [Bool]?
    @State private var started = Date()
    @State private var loading = true
    @FocusState private var typing: Bool

    struct KeyTerm: Hashable {
        var label: String
        var variants: [String]
    }

    var body: some View {
        Screen {
            Header(title: "Brain dump")
            if loading {
                ProgressView().frame(maxWidth: .infinity).padding(.top, Space.xxl)
            } else if let result {
                resultView(result)
            } else {
                writeView
            }
        } footer: {
            if !loading {
                if result == nil {
                    AppButton("Check", disabled: text.trimmingCharacters(in: .whitespacesAndNewlines).count < 15 || terms.isEmpty) { check() }
                } else {
                    AppButton("Study what I missed") {
                        dismiss()
                        Task {
                            try? await Task.sleep(for: .milliseconds(450))
                            router.open(.flashcards(subject, topic: topic, chapter: chapter))
                        }
                    }
                    AppButton("Done", tone: .secondary) { dismiss() }
                }
            }
        }
        .task { await load() }
    }

    private var writeView: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            if let info {
                Txt(info.specCode, .caption, color: Palette.blue)
                Txt(info.title, .title)
            }
            Txt("Write everything you remember. No notes.", .body, color: Palette.slate)
            TimelineView(.periodic(from: started, by: 1)) { ctx in
                let secs = Int(ctx.date.timeIntervalSince(started))
                HStack(spacing: 6) {
                    Image(systemName: "timer").foregroundStyle(Palette.blue)
                    Txt(String(format: "%d:%02d", secs / 60, secs % 60), .bodyStrong)
                }
            }
            TextField("Start typing…", text: $text, axis: .vertical)
                .lineLimit(10...30)
                .focused($typing)
                .font(TextStyle.body.font)
                .padding(Space.md)
                .frame(minHeight: 260, alignment: .topLeading)
                .background(Palette.tile, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        }
    }

    private func resultView(_ hits: [Bool]) -> some View {
        let got = hits.filter { $0 }.count
        return VStack(alignment: .leading, spacing: Space.md) {
            CardBox(tone: .ink, padding: Space.xl) {
                Txt("You remembered", .caption, color: Palette.highlight)
                Txt("\(got) of \(terms.count) key ideas", .display, color: Palette.white)
                ProgressBar(value: Double(got) / Double(max(1, terms.count)), color: Palette.highlight, track: Palette.white.opacity(0.2), height: 10)
            }
            if got > 0 {
                Txt("You covered", .heading)
                Flow(spacing: Space.xs) {
                    ForEach(Array(terms.enumerated()).filter { hits[$0.offset] }, id: \.offset) { _, t in
                        Label(t.label, systemImage: "checkmark").font(TextStyle.small.font.weight(.semibold))
                            .foregroundStyle(Palette.green).padding(.horizontal, Space.sm).padding(.vertical, 7)
                            .background(Palette.greenSoft, in: Capsule())
                    }
                }
            }
            if got < terms.count {
                Txt("You missed", .heading)
                Flow(spacing: Space.xs) {
                    ForEach(Array(terms.enumerated()).filter { !hits[$0.offset] }, id: \.offset) { _, t in
                        Text(verbatim: t.label).font(TextStyle.small.font.weight(.semibold))
                            .foregroundStyle(Palette.ink).padding(.horizontal, Space.sm).padding(.vertical, 7)
                            .background(Palette.tile, in: Capsule())
                    }
                }
            }
            CardBox(tone: .tile) {
                Txt("What you wrote", .caption, color: Palette.slate)
                Txt(text, .body)
            }
        }
    }

    private func load() async {
        let board = auth.profile?.board(for: subject) ?? .aqa
        let chapters = await ContentStore.shared.chapters(subject, board: board)
        info = chapters.first { $0.topic == topic && $0.chapter == chapter }
        let cards = ((try? await ContentStore.shared.cards(subject, profile: auth.profile)) ?? []).filter { $0.topic == topic && $0.chapter == chapter }
        terms = Self.keyTerms(cards)
        started = Date()
        loading = false
        typing = true
    }

    private func check() {
        typing = false
        let written = " " + Marking.canon(text) + " "
        let words = Set(written.split(separator: " ").map(String.init))
        let hits = terms.map { term in
            term.variants.contains { v in
                let c = Marking.canon(v)
                guard !c.isEmpty else { return false }
                if written.contains(" " + c + " ") || written.contains(" " + c + "s ") { return true }
                if c.count >= 6, !c.contains(" "), words.contains(where: { w in w.count >= 5 && (w.hasPrefix(String(c.prefix(c.count - 1))) || c.hasPrefix(String(w.prefix(w.count - 1)))) }) { return true }
                return false
            }
        }
        withAnimation(.easeOut(duration: 0.25)) { result = hits }
        let got = hits.filter { $0 }.count
        Self.saveScore(id: "\(subject.rawValue)-\(auth.profile?.board(for: subject).rawValue ?? "aqa")-\(topic)-\(chapter)", got: got, of: terms.count)
        let seconds = Date().timeIntervalSince(started)
        Minutes.add(seconds: seconds)
        if let uid = auth.userID {
            Practice.recordSession(userID: uid, kind: .flashcards, subject: subject, count: 1, correct: got * 2 >= terms.count ? 1 : 0, seconds: seconds, topic: topic)
        }
        PlanLog.finish("brainDump")
    }

    // MARK: Key ideas

    private static let stop: Set<String> = [
        "which", "there", "their", "these", "those", "where", "while", "about", "because", "between", "through", "during", "before", "after",
        "other", "being", "every", "using", "used", "makes", "made", "called", "would", "could", "should", "might", "into", "from", "with",
        "than", "then", "them", "they", "this", "that", "what", "when", "your", "more", "less", "most", "least", "some", "such", "only",
        "also", "each", "both", "have", "has", "does", "done", "will", "same", "different", "example", "answer", "number", "amount", "level",
        "increase", "increases", "decrease", "decreases", "higher", "lower", "change", "changes", "process", "around", "inside", "outside",
        "because", "therefore", "describe", "explain", "state", "give", "name", "means", "meaning",
    ]

    /// The key ideas of a spec point: gap answers and match-up items first (the
    /// card writers' own choice of what matters), then short correct options,
    /// then science words that come up on more than one card.
    static func keyTerms(_ cards: [Flashcard]) -> [KeyTerm] {
        var out: [KeyTerm] = []
        var seen = Set<String>()
        func add(_ label: String, _ variants: [String]) {
            let key = Marking.canon(label)
            guard key.count >= 3, key.split(separator: " ").count <= 4, !seen.contains(key), !(Double(key) != nil) else { return }
            seen.insert(key)
            out.append(KeyTerm(label: label, variants: variants.isEmpty ? [label] : variants))
        }
        for c in cards where c.kind == .gap {
            for list in c.gapAnswers { if let first = list.first { add(first, list) } }
        }
        for c in cards where c.kind == .match {
            for pair in c.pairs ?? [] { for item in pair where item.count <= 28 { add(item, [item]) } }
        }
        for c in cards where c.kind == .mcq {
            if let i = c.correct, let options = c.options, i < options.count, options[i].count <= 28 { add(options[i], [options[i]]) }
        }
        // Science words repeated across the spec point's answers.
        var counts: [String: Int] = [:]
        var display: [String: String] = [:]
        for c in cards {
            let text = [c.back, c.why].compactMap { $0 }.joined(separator: " ")
            let words = Set(text.split { !$0.isLetter && $0 != "-" }.map(String.init).filter { $0.count >= 6 })
            for w in words {
                let k = w.lowercased()
                guard !stop.contains(k) else { continue }
                counts[k, default: 0] += 1
                if display[k] == nil { display[k] = w }
            }
        }
        for (k, n) in counts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) where n >= 2 && out.count < 18 {
            add(display[k] ?? k, [k])
        }
        return Array(out.prefix(18))
    }

    // MARK: Scores (kept on the phone)

    static func saveScore(id: String, got: Int, of: Int) {
        UserDefaults.standard.set(["got": got, "of": of, "at": Dates.iso()], forKey: "g2m-dump-\(id)")
    }

    static func lastScore(id: String) -> (got: Int, of: Int, at: String)? {
        guard let d = UserDefaults.standard.dictionary(forKey: "g2m-dump-\(id)"), let got = d["got"] as? Int, let of = d["of"] as? Int, let at = d["at"] as? String else { return nil }
        return (got, of, at)
    }
}
