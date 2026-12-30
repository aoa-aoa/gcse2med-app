import Charts
import SwiftUI

// The past paper tracker, from the GCSE2Med Past Paper Tracker page: log a
// paper, see scores over time, and get the topics that cost marks back again
// after 3 days, then a week, then longer each time. Backup codes from the
// web tracker ("G2M1:...") can be pasted in, and the same codes work there.

// MARK: - Data

struct PastPaper: Codable, Identifiable, Equatable {
    var id: String
    var subject: String
    var board: String
    var series: String
    var paper: String
    var tier: String
    /// yyyy-MM-dd
    var date: String
    var score: Int
    var total: Int
    var topics: [String]
    var combined: Bool
    var redone: Bool
    var redoScore: Int?

    var percent: Int { total > 0 ? Int((Double(score) / Double(total) * 100).rounded()) : 0 }
    var redoPercent: Int? { redoScore.map { total > 0 ? Int((Double($0) / Double(total) * 100).rounded()) : 0 } }
    /// Combined papers are tracked apart from Triple ones.
    var group: String { subject + (combined ? " (Combined)" : "") }
    var name: String { [series, paper].filter { !$0.isEmpty }.joined(separator: ", ") }
    var day: Date { Dates.parse(date) ?? Date() }

    // The web tracker's names for the same things.
    private enum CodingKeys: String, CodingKey { case id, subject = "subj", board, series, paper, tier, date, score, total, topics, combined, redone = "redo", redoScore }

    init(id: String, subject: String, board: String, series: String, paper: String, tier: String, date: String, score: Int, total: Int, topics: [String], combined: Bool, redone: Bool = false, redoScore: Int? = nil) {
        self.id = id
        self.subject = subject
        self.board = board
        self.series = series
        self.paper = paper
        self.tier = tier
        self.date = date
        self.score = score
        self.total = total
        self.topics = topics
        self.combined = combined
        self.redone = redone
        self.redoScore = redoScore
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // The web page writes numbers, strings and 0/1 loosely, so read them that way.
        func value(_ key: CodingKeys) -> JSONValue? { try? c.decodeIfPresent(JSONValue.self, forKey: key) }
        func text(_ key: CodingKeys) -> String { value(key)?.stringValue ?? "" }
        func number(_ key: CodingKeys) -> Int? { value(key)?.stringValue.flatMap(Double.init).map { Int($0) } }
        func flag(_ key: CodingKeys) -> Bool { ["true", "1", "combined"].contains(text(key)) }
        id = text(.id)
        subject = text(.subject)
        board = text(.board)
        series = text(.series)
        paper = text(.paper)
        tier = text(.tier)
        date = text(.date)
        score = number(.score) ?? 0
        total = number(.total) ?? 0
        topics = value(.topics)?.arrayValue?.compactMap(\.stringValue) ?? []
        combined = flag(.combined)
        redone = flag(.redone)
        redoScore = number(.redoScore)
        if id.isEmpty { id = UUID().uuidString }
    }
}

struct Rested: Codable, Equatable {
    /// The day it was last revised.
    var last: String
    /// How many times in a row: each time it rests longer.
    var stage: Int

    init(last: String, stage: Int) {
        self.last = last
        self.stage = stage
    }

    init(from decoder: Decoder) throws {
        // Old web backups kept just the date.
        if let day = try? decoder.singleValueContainer().decode(String.self) {
            last = day
            stage = 0
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        last = try c.decode(String.self, forKey: .last)
        stage = (try? c.decode(Int.self, forKey: .stage)) ?? 0
    }
}

struct PaperBook: Codable, Equatable {
    var papers: [PastPaper] = []
    /// "Subject|topic in lower case" → when it was last revised.
    var mastered: [String: Rested] = [:]
}

/// The topic lists you pick lost marks from.
struct PaperTopicGroup: Decodable, Hashable {
    var subject: String
    var board: String
    var group: String
    /// 0 any paper, 1, 2, or 3 for both.
    var paper: Int
    var separate: Bool
    var topics: [String]

    private static let all: [PaperTopicGroup] = StudyFiles.json("paper-topics.json", as: [PaperTopicGroup].self) ?? []

    static func list(subject: String, board: String, combined: Bool) -> [PaperTopicGroup] {
        let mine = all.filter { $0.subject == subject && ($0.board == board || $0.board.isEmpty) }
        guard combined else { return mine }
        return mine.filter { !$0.separate }.compactMap { g in
            var g = g
            g.topics.removeAll { $0.lowercased().hasSuffix("(triple)") }
            return g.topics.isEmpty ? nil : g
        }
    }
}

/// A topic that cost marks, and where it is in its spaced repeats.
struct WeakTopic: Identifiable {
    enum State: Equatable { case fresh, due, resting(until: String) }
    var id: String
    var group: String
    var name: String
    var papers: Int
    var state: State
    var nextStage: Int
}

struct PaperSummary: Identifiable {
    var id: String
    var subject: String
    var scores: [Int]
    var average: Int
    var best: Int { scores.max() ?? 0 }
    var latest: Int { scores.last ?? 0 }
}

@MainActor
@Observable
final class PaperStore {
    static let shared = PaperStore()
    static let subjects = ["Maths", "Biology", "Chemistry", "Physics", "English Language", "Other"]
    private static let key = "papers"
    /// Days a topic rests for after each time it's revised.
    private static let rests = [3, 7, 16, 35, 70, 120]

    private(set) var book = PaperBook()
    @ObservationIgnored private var userID: String?

    var papers: [PastPaper] { book.papers.sorted { $0.date > $1.date } }

    /// Loads this student's papers: the phone's copy now, the account's if it is newer.
    func open(_ id: String) async {
        if userID != id {
            userID = id
            book = StudentData.local(Self.key, as: PaperBook.self, userID: id) ?? PaperBook()
        }
        if let newer = await StudentData.pull(Self.key, as: PaperBook.self, userID: id), userID == id { book = newer }
    }

    private func save() {
        if let userID { StudentData.save(Self.key, book, userID: userID) }
    }

    func paper(_ id: String) -> PastPaper? { book.papers.first { $0.id == id } }

    func put(_ p: PastPaper) {
        if let i = book.papers.firstIndex(where: { $0.id == p.id }) { book.papers[i] = p } else { book.papers.append(p) }
        save()
    }

    func delete(_ id: String) {
        book.papers.removeAll { $0.id == id }
        save()
    }

    // MARK: Scores

    var summaries: [PaperSummary] {
        Dictionary(grouping: book.papers, by: \.group).map { group, list in
            let scores = list.sorted { $0.date < $1.date }.map(\.percent)
            return PaperSummary(id: group, subject: list[0].subject, scores: scores, average: Self.average(scores))
        }
        .sorted { a, b in
            let x = Self.subjects.firstIndex(of: a.subject) ?? 99, y = Self.subjects.firstIndex(of: b.subject) ?? 99
            return x != y ? x < y : a.id < b.id
        }
    }

    /// Recent papers count more, and getting better counts more than one bad day.
    static func average(_ scores: [Int]) -> Int {
        guard let first = scores.first else { return 0 }
        var avg = Double(first)
        for s in scores.dropFirst() {
            let v = Double(s)
            avg += (v > avg ? 0.5 : 0.15) * (v - avg)
        }
        return Int(avg.rounded())
    }

    // MARK: Topics to revisit

    /// Topics from papers not redone yet, due ones first, then the most common.
    var weakTopics: [WeakTopic] {
        struct Tally { var group: String; var name: String; var count = 0; var last = "" }
        var tallies: [String: Tally] = [:]
        for p in book.papers where !p.redone {
            for t in p.topics {
                let key = "\(p.group)|\(t.lowercased())"
                var tally = tallies[key] ?? Tally(group: p.group, name: t)
                tally.count += 1
                tally.last = max(tally.last, p.date)
                tallies[key] = tally
            }
        }
        let today = Dates.dayKey(Date())
        let list = tallies.map { key, t -> WeakTopic in
            // Revised since the last paper that flagged it? Then it rests until it's due again.
            if let m = book.mastered[key], t.last <= m.last {
                let until = Self.day(m.last, plus: Self.rests[min(m.stage, Self.rests.count - 1)])
                return WeakTopic(id: key, group: t.group, name: t.name, papers: t.count, state: today >= until ? .due : .resting(until: until), nextStage: m.stage + 1)
            }
            return WeakTopic(id: key, group: t.group, name: t.name, papers: t.count, state: .fresh, nextStage: 0)
        }
        func rank(_ s: WeakTopic.State) -> Int {
            switch s {
            case .due: 0
            case .fresh: 1
            case .resting: 2
            }
        }
        return list.sorted { a, b in
            if rank(a.state) != rank(b.state) { return rank(a.state) < rank(b.state) }
            return a.papers != b.papers ? a.papers > b.papers : a.name < b.name
        }
    }

    func revised(_ t: WeakTopic) {
        book.mastered[t.id] = Rested(last: Dates.dayKey(Date()), stage: t.nextStage)
        save()
    }

    func bringBack(_ t: WeakTopic) {
        book.mastered[t.id] = nil
        save()
    }

    private static func day(_ s: String, plus days: Int) -> String {
        guard let d = Dates.parse(s) else { return s }
        return Dates.dayKey(d.addingTimeInterval(Double(days) * 86_400 + 43_200))
    }

    // MARK: Sharing

    /// A short progress note for WhatsApp.
    var report: String {
        let topics = weakTopics
        var lines = ["My GCSE2MED past paper progress"]
        for s in summaries {
            lines.append("\(s.id): \(s.scores.count) paper\(s.scores.count == 1 ? "" : "s"), latest \(s.latest)%")
            let fix = topics.filter { $0.group == s.id && !$0.isResting }.prefix(4).map(\.name)
            if !fix.isEmpty { lines.append("  Still to fix: " + fix.joined(separator: ", ")) }
        }
        return lines.joined(separator: "\n")
    }

    var backup: String {
        guard let data = try? JSONEncoder().encode(book) else { return "" }
        return "G2M1:" + data.base64EncodedString()
    }

    /// Adds the papers in a backup code. Returns how many were new, or nil if the code is wrong.
    func restore(_ code: String) -> Int? {
        let raw = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.hasPrefix("G2M1:"), let data = Data(base64Encoded: String(raw.dropFirst(5))),
              let other = try? JSONDecoder().decode(PaperBook.self, from: data) else { return nil }
        let have = Set(book.papers.map(\.id))
        let new = other.papers.filter { !have.contains($0.id) && $0.total > 0 }
        book.papers += new
        book.mastered.merge(other.mastered) { mine, theirs in mine.last >= theirs.last ? mine : theirs }
        save()
        return new.count
    }
}

extension WeakTopic {
    var isResting: Bool { if case .resting = state { true } else { false } }
}

// MARK: - Pieces

/// A percentage, coloured by how it went.
struct ScorePill: View {
    let percent: Int

    static func color(_ p: Int) -> Color { p >= 70 ? Palette.green : p >= 50 ? Palette.amber : Palette.red }

    var body: some View {
        Text(verbatim: "\(percent)%")
            .font(TextStyle.bodyStrong.font)
            .monospacedDigit()
            .foregroundStyle(Self.color(percent))
            .padding(.horizontal, Space.sm)
            .frame(minHeight: 32)
            .background(Self.color(percent).opacity(0.13), in: Capsule())
    }
}

/// Scores over time, one line per paper, with a dashed line at 70%.
private struct ScoreChart: View {
    let papers: [PastPaper]

    var body: some View {
        let points = papers.sorted { $0.date < $1.date }
        Chart {
            RuleMark(y: .value("Goal", 70))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Palette.mistStrong)
            ForEach(points) { p in
                LineMark(x: .value("Date", p.day), y: .value("Score", p.percent))
                    .foregroundStyle(by: .value("Paper", p.paper))
                PointMark(x: .value("Date", p.day), y: .value("Score", p.percent))
                    .foregroundStyle(by: .value("Paper", p.paper))
            }
        }
        .chartYScale(domain: 0...100)
        .chartYAxis { AxisMarks(values: [0, 50, 100]) }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .chartForegroundStyleScale(range: [Palette.blue, Palette.green, Palette.flame, Palette.sky])
        .chartLegend(Set(points.map(\.paper)).count > 1 ? .visible : .hidden)
        .frame(height: 180)
    }
}

// MARK: - Tracker

struct PapersView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var store = PaperStore.shared
    @State private var group: String?
    @State private var showResting = false
    @State private var backingUp = false

    var body: some View {
        let summaries = store.summaries
        let current = summaries.first { $0.id == group }
        Screen {
            Header(title: "Past papers") {
                Menu {
                    Button("Send to my tutor", systemImage: "paperplane") { sendReport() }
                    Button("Backup code", systemImage: "arrow.up.doc") { backingUp = true }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44).background(Palette.tile, in: Circle())
                }
                .accessibilityLabel("More")
            }
            if store.papers.isEmpty {
                EmptyState(icon: "doc.text", title: "Log your first past paper", message: "Your scores and weak topics show up here.")
            } else {
                filters(summaries)
                if let current { scoreCard(current) }
                topicsSection
                papersSection
            }
        } footer: {
            AppButton("Log a paper", icon: "plus") { router.open(.logPaper(nil)) }
        }
        .task { if let uid = auth.userID { await store.open(uid) } }
        .sheet(isPresented: $backingUp) { BackupView().environment(auth) }
    }

    private func filters(_ summaries: [PaperSummary]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                Chip(label: "All", selected: group == nil) { group = nil }
                ForEach(summaries) { s in Chip(label: s.id, selected: group == s.id) { group = s.id } }
            }
            .padding(.horizontal, Space.lg)
        }
        .padding(.horizontal, -Space.lg)
    }

    private func scoreCard(_ s: PaperSummary) -> some View {
        CardBox(spacing: Space.md) {
            HStack(alignment: .firstTextBaseline) {
                Txt("\(s.average)%", .display, color: ScorePill.color(s.average))
                Txt("average", .small, color: Palette.slate)
                Spacer()
                Txt("Best \(s.best)%", .small, color: Palette.slate)
            }
            if s.scores.count > 1 { ScoreChart(papers: store.papers.filter { $0.group == s.id }) }
        }
    }

    // MARK: Topics

    private var topicsSection: some View {
        let mine = store.weakTopics.filter { group == nil || $0.group == group }
        let active = mine.filter { !$0.isResting }
        let resting = mine.filter(\.isResting)
        return VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle(title: "To revisit")
            CardBox(spacing: 0) {
                if active.isEmpty { Txt("Nothing right now", color: Palette.slate).frame(minHeight: 48) }
                ForEach(Array(active.enumerated()), id: \.element.id) { i, t in
                    if i > 0 { Rule() }
                    topicRow(t)
                }
                if !resting.isEmpty {
                    Rule()
                    DropButton(open: showResting, height: 48, action: { showResting.toggle() }) {
                        Txt("\(resting.count) resting", .small, color: Palette.slate).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if showResting { ForEach(resting) { restingRow($0) } }
                }
            }
        }
    }

    private func topicRow(_ t: WeakTopic) -> some View {
        HStack(spacing: Space.sm) {
            Button {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                withAnimation(.easeOut(duration: 0.25)) { store.revised(t) }
            } label: { Tick(on: false) }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Mark \(t.name) revised")
            VStack(alignment: .leading, spacing: 0) {
                Txt(t.name, .bodyStrong, lines: 2)
                if group == nil { Txt(t.group, .small, color: Palette.slate) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if t.state == .due { Tag(label: "Due", tone: .highlight) } else if t.papers > 1 { Tag(label: "\(t.papers) papers", tone: t.papers > 2 ? .red : .amber) }
        }
        .frame(minHeight: 58)
    }

    private func restingRow(_ t: WeakTopic) -> some View {
        HStack(spacing: Space.sm) {
            Button { withAnimation(.easeOut(duration: 0.25)) { store.bringBack(t) } } label: { Tick(on: true) }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Bring \(t.name) back")
            Txt(t.name, color: Palette.slate, lines: 1).frame(maxWidth: .infinity, alignment: .leading)
            if case let .resting(until) = t.state { Txt("Back \(Dates.formatDay(until))", .small, color: Palette.slate) }
        }
        .frame(minHeight: 48)
    }

    // MARK: Papers

    private var papersSection: some View {
        let list = store.papers.filter { group == nil || $0.group == group }
        return VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle(title: "Your papers")
            CardBox(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Rule() }
                    RowView(subject: SubjectID.named(p.subject) ?? .maths, title: p.name.isEmpty ? p.group : p.name,
                            subtitle: "\(p.group), \(Dates.formatDay(p.date))", onPress: { router.open(.paper(p.id)) }) { ScorePill(percent: p.redoPercent ?? p.percent) }
                }
            }
        }
    }

    private func sendReport() {
        var link = URLComponents(string: "https://wa.me/447510036746")!
        link.queryItems = [URLQueryItem(name: "text", value: store.report)]
        if let url = link.url { UIApplication.shared.open(url) }
    }
}

/// Move papers between phones or from the web tracker.
private struct BackupView: View {
    @State private var store = PaperStore.shared
    @State private var code = ""
    @State private var msg: (ok: Bool, text: String)?

    var body: some View {
        Screen {
            Header(title: "Backup code")
            if let msg { Banner(tone: msg.ok ? .green : .red, text: msg.text) }
            Txt("Works with the GCSE2MED web tracker too.", color: Palette.slate)
            AppButton("Copy my code", icon: "doc.on.doc") {
                UIPasteboard.general.string = store.backup
                msg = (true, "Copied.")
            }
            Field(label: "Restore from a code", text: $code, placeholder: "G2M1:…", capitalization: .never, autocorrect: false)
            AppButton("Restore", tone: .secondary, disabled: code.isEmpty) {
                if let n = store.restore(code) { msg = (true, n == 0 ? "You already have all of these." : "Added \(n) paper\(n == 1 ? "" : "s").") } else { msg = (false, "That code isn't right. Copy the whole thing.") }
            }
        }
    }
}

// MARK: - One paper

struct PaperView: View {
    let id: String
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var store = PaperStore.shared
    @State private var redo = ""
    @State private var redoing = false
    @State private var confirmDelete = false

    var body: some View {
        Screen {
            Header(title: store.paper(id)?.group ?? "Past paper")
            if let p = store.paper(id) {
                VStack(alignment: .leading, spacing: 2) {
                    Txt("\(p.percent)%", .display, color: ScorePill.color(p.percent))
                    Txt("\(p.score) out of \(p.total)", .bodyStrong)
                    Txt([p.board, p.name, p.tier == "No tier" ? "" : p.tier, Dates.formatDay(p.date)].filter { !$0.isEmpty }.joined(separator: ", "), color: Palette.slate)
                }
                if !p.topics.isEmpty {
                    SectionTitle(title: "Lost marks on")
                    Flow { ForEach(p.topics, id: \.self) { Tag(label: $0, tone: .blue) } }
                }
                redoSection(p)
                CardBox(spacing: 0) {
                    RowView(icon: "pencil", title: "Edit") { router.open(.logPaper(id)) }
                    Rule()
                    RowView(icon: "trash", title: "Delete", tint: Palette.red) { confirmDelete = true }
                }
            }
        }
        .alert("Delete this paper?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { store.delete(id); dismiss() }
        }
    }

    @ViewBuilder private func redoSection(_ p: PastPaper) -> some View {
        SectionTitle(title: "Redo it")
        if p.redone {
            CardBox {
                HStack {
                    Txt("Redone", .bodyStrong)
                    Spacer()
                    if let again = p.redoPercent {
                        let gain = again - p.percent
                        Txt("\(gain >= 0 ? "+" : "")\(gain)%", .bodyStrong, color: gain >= 0 ? Palette.green : Palette.red)
                        ScorePill(percent: again)
                    }
                }
                AppButton("Undo", tone: .ghost, compact: true) { change(p) { $0.redone = false; $0.redoScore = nil } }
            }
        } else {
            CardBox {
                HStack(spacing: Space.sm) {
                    TextField("New mark", text: $redo).keyboardType(.numberPad).modifier(InputStyle())
                    Txt("out of \(p.total)", color: Palette.slate)
                }
                AppButton("Save", tone: .secondary) {
                    change(p) { $0.redone = true; $0.redoScore = Int(redo).map { min(max(0, $0), p.total) } }
                }
            }
        }
    }

    private func change(_ p: PastPaper, _ edit: (inout PastPaper) -> Void) {
        var next = p
        edit(&next)
        store.put(next)
    }
}

// MARK: - Log a paper

struct LogPaperView: View {
    let editing: String?
    @Environment(AuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var store = PaperStore.shared
    @State private var ready = false

    @State private var subject = "Maths"
    @State private var board = "AQA"
    @State private var combined = false
    @State private var series = ""
    @State private var paper = 1
    @State private var paperName = ""
    @State private var tier = "Higher"
    @State private var date = Date()
    @State private var score = ""
    @State private var total = ""
    @State private var topics: [String] = []
    @State private var openGroup: String?
    @State private var custom = ""
    @State private var error: String?

    private static let sciences = ["Biology", "Chemistry", "Physics"]
    private var isScience: Bool { Self.sciences.contains(subject) }
    private var boards: [String] { subject == "English Language" ? ["AQA", "Edexcel", "OCR", "WJEC / Eduqas"] : ["AQA", "Edexcel", "OCR"] }
    private var paperCount: Int { subject == "Maths" ? 3 : 2 }

    var body: some View {
        Screen {
            Header(title: editing == nil ? "Log a paper" : "Edit paper")
            if let error { Banner(tone: .red, text: error) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(PaperStore.subjects, id: \.self) { s in Chip(label: s, selected: subject == s) { pick(s) } }
                }
                .padding(.horizontal, Space.lg)
            }
            .padding(.horizontal, -Space.lg)
            details
            topicPicker
        } footer: {
            AppButton(editing == nil ? "Save paper" : "Save changes", action: save)
        }
        .onAppear(perform: start)
        .onChange(of: board) { old, _ in if ready && old != board { topics = []; useUsualTotal() } }
    }

    private var details: some View {
        CardBox(spacing: Space.md) {
            option("Exam board", boardOptions, $board)
            if isScience { option("Course", [("combined", "Combined"), ("triple", "Separate")], courseChoice) }
            option("Paper", paperOptions, paperChoice)
            if subject != "English Language" { option("Tier", [("Foundation", "Foundation"), ("Higher", "Higher")], $tier) }
            Field(label: "Series", text: $series, placeholder: "June 2024", autocorrect: false)
            HStack(spacing: Space.sm) {
                Field(label: "Your mark", text: $score, keyboard: .numberPad)
                Field(label: "Out of", text: $total, placeholder: "80", keyboard: .numberPad)
            }
            DatePicker(selection: $date, in: ...Date(), displayedComponents: .date) { Txt("Date done", .bodyStrong) }
        }
    }

    private var boardOptions: [(id: String, label: String)] { boards.map { (id: $0, label: $0 == "WJEC / Eduqas" ? "WJEC" : $0) } }
    private var paperOptions: [(id: String, label: String)] { (1...paperCount).map { (id: String($0), label: "Paper \($0)") } }

    private var courseChoice: Binding<String> {
        Binding(get: { combined ? "combined" : "triple" }, set: { choice in
            combined = choice == "combined"
            topics = []
            useUsualTotal()
        })
    }

    private var paperChoice: Binding<String> {
        Binding(get: { String(paper) }, set: { choice in
            paper = Int(choice) ?? 1
            paperName = ""
        })
    }

    private func option(_ label: String, _ options: [(id: String, label: String)], _ selection: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Txt(label, .small, color: Palette.slate)
            Segmented(options: options, selection: selection, track: Palette.tile)
        }
    }

    // MARK: Topics

    @ViewBuilder private var topicPicker: some View {
        SectionTitle(title: "Where did you lose marks?")
        if !topics.isEmpty {
            Flow {
                ForEach(topics, id: \.self) { t in
                    Chip(label: t, selected: true, icon: "xmark") { topics.removeAll { $0 == t } }
                }
            }
        }
        let groups = PaperTopicGroup.list(subject: subject, board: board, combined: isScience && combined)
        CardBox(spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.element) { i, g in
                if i > 0 { Rule() }
                DropButton(open: openGroup == g.group, action: { openGroup = openGroup == g.group ? nil : g.group }) {
                    Txt(g.group, .bodyStrong, lines: 2).frame(maxWidth: .infinity, alignment: .leading)
                    let n = g.topics.filter(topics.contains).count
                    if n > 0 { Tag(label: "\(n)", tone: .blue) }
                }
                if openGroup == g.group {
                    ForEach(g.topics, id: \.self) { t in topicRow(t) }
                }
            }
            if !groups.isEmpty { Rule() }
            HStack(spacing: Space.xs) {
                TextField("Add your own", text: $custom).font(TextStyle.body.font).onSubmit(addCustom)
                if !custom.isEmpty { AppButton("Add", tone: .ghost, compact: true, action: addCustom) }
            }
            .frame(minHeight: 54)
        }
    }

    private func topicRow(_ t: String) -> some View {
        let on = topics.contains(t)
        return Button { if on { topics.removeAll { $0 == t } } else { topics.append(t) } } label: {
            HStack(spacing: Space.sm) {
                Tick(on: on, square: true)
                Txt(t, lines: 2).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func addCustom() {
        let t = custom.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty, !topics.contains(where: { $0.lowercased() == t.lowercased() }) { topics.append(t) }
        custom = ""
    }

    // MARK: Filling in and saving

    private func pick(_ s: String) {
        guard s != subject else { return }
        subject = s
        topics = []
        openGroup = nil
        paper = min(paper, paperCount)
        useProfile()
    }

    /// Starts from the student's own board, course and tier.
    private func useProfile() {
        guard let p = auth.profile else { return }
        if let s = SubjectID.named(subject) {
            board = p.board(for: s).name
            tier = p.higher(for: s) ? "Higher" : "Foundation"
        }
        combined = isScience && !p.isTriple
        useUsualTotal()
    }

    /// What this paper is usually out of. Easy to change if theirs was different.
    private func useUsualTotal() {
        if subject == "Maths" {
            total = board == "OCR" ? "100" : "80"
        } else if isScience {
            total = combined ? (board == "AQA" ? "70" : "60") : (board == "OCR" ? "90" : "100")
        } else {
            total = subject == "English Language" && board == "AQA" ? "80" : ""
        }
    }

    private func start() {
        guard !ready else { return }
        if let editing, let p = store.paper(editing) {
            subject = p.subject
            board = p.board
            combined = p.combined
            series = p.series
            paper = p.paper.first(where: \.isNumber).flatMap { Int(String($0)) } ?? 1
            paperName = p.paper
            tier = p.tier
            date = p.day
            score = "\(p.score)"
            total = "\(p.total)"
            topics = p.topics
        } else {
            subject = auth.profile?.subjectIDs.first.map { $0 == .english ? "English Language" : $0.name } ?? "Maths"
            useProfile()
        }
        Task { ready = true }
    }

    private func save() {
        guard let got = Int(score), let outOf = Int(total), outOf > 0, got >= 0, got <= outOf else {
            error = "Add your mark and what it's out of."
            return
        }
        let old = editing.flatMap(store.paper)
        store.put(PastPaper(
            id: old?.id ?? UUID().uuidString, subject: subject, board: board, series: series.trimmingCharacters(in: .whitespaces),
            paper: paperName.isEmpty ? "Paper \(paper)" : paperName, tier: subject == "English Language" ? "No tier" : tier, date: Dates.dayKey(date),
            score: got, total: outOf, topics: topics, combined: isScience && combined, redone: old?.redone ?? false, redoScore: old?.redoScore
        ))
        dismiss()
    }
}
