import SwiftUI

// The spec checklist, from the GCSE2MED Biology, Chemistry and Physics
// trackers: every point on the specification, ticked by the student, with
// the flashcards for each section one tap away.

struct SpecList: Decodable {
    struct Point: Decodable, Identifiable {
        var id: String
        var ref: String
        var text: String
        /// Higher tier only, separate science only, required practical.
        var h: Bool?
        var s: Bool?
        var p: Bool?
    }

    struct Section: Decodable, Identifiable {
        var code: String
        var title: String
        var points: [Point]
        var id: String { code }
    }

    struct Topic: Decodable, Identifiable {
        var id: String
        var title: String
        var spec: String
        var paper: String
        var sections: [Section]
    }

    var subject: String
    var board: String
    var topics: [Topic]

    /// The points on this student's course and tier.
    static func load(_ subject: SubjectID, profile: Profile?) -> [Topic] {
        guard let all = StudyFiles.json("spec-checklist.json", as: [SpecList].self) else { return [] }
        let board = (profile?.board(for: subject) ?? .aqa).rawValue
        let triple = profile?.isTriple == true, higher = profile?.scienceHigher ?? true
        guard let mine = all.first(where: { $0.subject == subject.rawValue && $0.board == board }) else { return [] }
        return mine.topics.compactMap { t in
            var t = t
            t.sections = t.sections.compactMap { s in
                var s = s
                s.points.removeAll { ($0.h == true && !higher) || ($0.s == true && !triple) }
                return s.points.isEmpty ? nil : s
            }
            return t.sections.isEmpty ? nil : t
        }
    }
}

@MainActor
@Observable
final class ChecklistStore {
    static let shared = ChecklistStore()
    private static let key = "spec-checklist"

    /// Point id → 1 not yet, 2 nearly, 3 got it.
    private(set) var marks: [String: Int] = [:]
    @ObservationIgnored private var userID: String?

    func open(_ id: String) async {
        if userID != id {
            userID = id
            marks = StudentData.local(Self.key, as: [String: Int].self, userID: id) ?? [:]
        }
        if let newer = await StudentData.pull(Self.key, as: [String: Int].self, userID: id), userID == id { marks = newer }
    }

    /// Each tap moves a point on: not yet, nearly, got it, then clear.
    func tap(_ id: String) {
        let next = ((marks[id] ?? 0) + 1) % 4
        marks[id] = next == 0 ? nil : next
        if let userID { StudentData.save(Self.key, marks, userID: userID) }
    }

    static func color(_ mark: Int) -> Color {
        switch mark {
        case 1: Palette.red
        case 2: Palette.amber
        case 3: Palette.green
        default: Palette.mistStrong
        }
    }
}

struct ChecklistView: View {
    let subject: SubjectID
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var store = ChecklistStore.shared
    @State private var topics: [SpecList.Topic]?
    @State private var cardKeys: [String: String] = [:]
    @State private var openTopic: String?
    @State private var openSection: String?

    var body: some View {
        Screen {
            Header(title: "\(subject.name) checklist") {
                Txt(auth.profile?.board(for: subject).name ?? "", .small, color: Palette.slate)
            }
            if let topics {
                summary(topics)
                CardBox(spacing: 0) {
                    ForEach(Array(topics.enumerated()), id: \.element.id) { i, t in
                        if i > 0 { Rule() }
                        topic(t)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, Space.xxl)
            }
        }
        .task {
            guard topics == nil else { return }
            if let uid = auth.userID { await store.open(uid) }
            topics = SpecList.load(subject, profile: auth.profile)
            // Edexcel cards are grouped by topic, so its topics link by "Topic 4".
            let cards = (try? await ContentStore.shared.flashcardTopics(subject, board: auth.profile?.board(for: subject) ?? .aqa)) ?? []
            cardKeys = Dictionary(cards.map { ($0.spec, $0.key) }, uniquingKeysWith: { a, _ in a })
        }
    }

    // MARK: Summary

    private func summary(_ topics: [SpecList.Topic]) -> some View {
        let points = topics.flatMap(\.sections).flatMap(\.points)
        let counts = [3, 2, 1].map { (m: Int) in (mark: m, n: points.filter { store.marks[$0.id] == m }.count) }
        let done = counts.reduce(0) { $0 + $1.n }
        return CardBox {
            HStack(alignment: .firstTextBaseline) {
                Txt("\(done)", .display)
                Txt("of \(points.count) points", .small, color: Palette.slate)
                Spacer()
            }
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(counts, id: \.mark) { c in
                        ChecklistStore.color(c.mark).frame(width: geo.size.width * CGFloat(c.n) / CGFloat(max(1, points.count)))
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 12)
            .background(Palette.tile)
            .clipShape(Capsule())
            HStack(spacing: Space.md) {
                key(1, "Not yet")
                key(2, "Nearly")
                key(3, "Got it")
            }
        }
    }

    private func key(_ mark: Int, _ label: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(ChecklistStore.color(mark)).frame(width: 10, height: 10)
            Txt(label, .small, color: Palette.slate)
        }
    }

    // MARK: Topics, sections, points

    @ViewBuilder private func topic(_ t: SpecList.Topic) -> some View {
        let points = t.sections.flatMap(\.points)
        let open = openTopic == t.id
        DropButton(open: open, action: { openTopic = open ? nil : t.id; openSection = nil }) {
            MiniRing(value: share(points), color: Palette.subject(subject))
            Txt(t.title, .bodyStrong, lines: 2).frame(maxWidth: .infinity, alignment: .leading)
        }
        if open {
            ForEach(t.sections) { s in section(s, in: t) }
        }
    }

    @ViewBuilder private func section(_ s: SpecList.Section, in t: SpecList.Topic) -> some View {
        let id = "\(t.id)-\(s.code)"
        let open = openSection == id
        Rule()
        DropButton(open: open, action: { openSection = open ? nil : id }) {
            VStack(alignment: .leading, spacing: 0) {
                Txt(s.title, .bodyStrong, lines: 2)
                Txt(s.code, .small, color: Palette.slate)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Txt("\(s.points.filter { store.marks[$0.id] != nil }.count)/\(s.points.count)", .small, color: Palette.slate)
        }
        .padding(.leading, Space.sm)
        if open {
            VStack(alignment: .leading, spacing: 0) {
                if let route = cards(s, in: t) {
                    PlayRow(title: "Flashcards for this") { router.open(route) }
                }
                ForEach(s.points) { p in point(p) }
            }
            .padding(.leading, Space.sm)
            .padding(.bottom, Space.sm)
        }
    }

    private func point(_ p: SpecList.Point) -> some View {
        let mark = store.marks[p.id] ?? 0
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            store.tap(p.id)
        } label: {
            HStack(alignment: .top, spacing: Space.sm) {
                ZStack {
                    Circle().fill(mark == 0 ? Color.clear : ChecklistStore.color(mark))
                    Circle().strokeBorder(ChecklistStore.color(mark), lineWidth: 2)
                    if mark == 3 { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Palette.white) }
                }
                .frame(width: 24, height: 24)
                Txt(p.text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(PressStyle())
        .accessibilityValue(["Not marked", "Not yet", "Nearly", "Got it"][mark])
    }

    private func share(_ points: [SpecList.Point]) -> Double {
        Double(points.filter { store.marks[$0.id] == 3 }.count) / Double(max(1, points.count))
    }

    /// The flashcards for a section: by spec section on AQA and OCR, by topic on Edexcel.
    private func cards(_ s: SpecList.Section, in t: SpecList.Topic) -> Route? {
        if auth.profile?.board(for: subject) == .edexcel { return cardKeys[t.spec].map { .flashcards(subject, topic: $0) } }
        if t.sections.count == 1, let key = cardKeys[t.spec], s.code == t.spec { return .flashcards(subject, topic: key) }
        return .flashcards(subject, filter: "sec:\(s.code)")
    }
}
