import Foundation

// Recording practice. Flashcards use the same box system as the website
// (box 1 = new or wrong, up to box 5), saved to card_progress so a card learned
// on the phone is learned on the website too. Questions go to
// question_attempts, which drives the weak-spot map.

struct CardState: Codable {
    var box: Int
    var reviews: Int
    var lapses: Int
    var dueAt: String

    var isDue: Bool { (Dates.parse(dueAt) ?? .distantFuture) <= Date() }
}

@MainActor
enum Practice {
    private static let boxDays = [0, 0, 1, 3, 7, 16, 35]
    private static var api: API { API.shared }

    static func loadCardStates(userID: String, subject: SubjectID) async -> [String: CardState] {
        struct Row: Decodable { var cardId: String; var box: Int; var reviews: Int; var lapses: Int; var dueAt: String }
        // Filter by user: tutors can also read their students' rows.
        let rows: [Row] = (try? await api.from("card_progress").select("card_id,box,reviews,lapses,due_at").eq("user_id", userID).eq("subject", subject.rawValue).limit(5000).fetch()) ?? []
        return Dictionary(rows.map { ($0.cardId, CardState(box: $0.box, reviews: $0.reviews, lapses: $0.lapses, dueAt: $0.dueAt)) }, uniquingKeysWith: { a, _ in a })
    }

    static func next(_ prev: CardState?, correct: Bool) -> CardState {
        let box = correct ? min(5, (prev?.box ?? 1) + 1) : 1
        return CardState(
            box: box,
            reviews: (prev?.reviews ?? 0) + 1,
            lapses: (prev?.lapses ?? 0) + (correct ? 0 : 1),
            dueAt: Dates.iso(Date().addingTimeInterval(Double(boxDays[box]) * 86_400))
        )
    }

    /// The three answers on a flashcard, as on the GCSE2MED flashcard site.
    enum Rating: String {
        /// Comes back in a few cards, then tomorrow.
        case notYet = "again"
        /// Comes back later in the round, then sooner than a "got it".
        case nearly = "hard"
        /// Comes back in a few days, longer each time.
        case gotIt = "good"

        var label: String {
            switch self {
            case .notYet: "Not yet"
            case .nearly: "Nearly"
            case .gotIt: "Got it"
            }
        }
    }

    static func next(_ prev: CardState?, rating: Rating) -> CardState {
        let box: Int
        let days: Double
        switch rating {
        case .gotIt:
            box = min(5, (prev?.box ?? 1) + 1)
            days = Double(boxDays[box])
        case .nearly:
            box = max(2, prev?.box ?? 2)
            days = max(1, Double(boxDays[box]) / 2)
        case .notYet:
            box = 1
            days = 0
        }
        return CardState(
            box: box,
            reviews: (prev?.reviews ?? 0) + 1,
            lapses: (prev?.lapses ?? 0) + (rating == .notYet ? 1 : 0),
            dueAt: Dates.iso(Date().addingTimeInterval(days * 86_400))
        )
    }

    /// When a card rated this way comes back, in words ("tomorrow", "in 3 days").
    static func comesBack(_ prev: CardState?, rating: Rating) -> String {
        switch rating {
        case .notYet: return "in a few cards"
        case .nearly: return "later this round"
        case .gotIt:
            let days = boxDays[min(5, (prev?.box ?? 1) + 1)]
            return days <= 1 ? "tomorrow" : "in \(days) days"
        }
    }

    static func recordCard(userID: String, subject: SubjectID, cardID: String, topic: String, state: CardState, correct: Bool) {
        recordCard(userID: userID, subject: subject, cardID: cardID, topic: topic, state: state, rating: correct ? .gotIt : .notYet)
    }

    static func recordCard(userID: String, subject: SubjectID, cardID: String, topic: String, state: CardState, rating: Rating) {
        Outbox.shared.send(.init(table: "card_progress", op: .upsert, rows: [[
            "user_id": .string(userID), "subject": .string(subject.rawValue), "card_id": .string(cardID), "topic": .string(topic),
            "box": .number(Double(state.box)), "reviews": .number(Double(state.reviews)), "lapses": .number(Double(state.lapses)),
            "last_result": .string(rating.rawValue), "due_at": .string(state.dueAt), "updated_at": .string(Dates.iso()),
        ]]))
    }

    static func recordQuestion(userID: String, subject: SubjectID, questionID: String, topic: String, correct: Bool, confident: Bool?, mistake: MistakeType?) {
        Outbox.shared.send(.init(table: "question_attempts", op: .insert, rows: [[
            "user_id": .string(userID), "source": "app", "subject": .string(subject.rawValue), "topic": .string(topic),
            "question_id": .string(questionID), "correct": .bool(correct), "confident": .from(confident),
            "mistake_type": .from(mistake?.rawValue), "answered_at": .string(Dates.iso()),
        ]]))
    }

    enum SessionKind: String { case flashcards, questions }

    static func recordSession(userID: String, kind: SessionKind, subject: SubjectID, count: Int, correct: Int, seconds: Double, topic: String? = nil) {
        guard count > 0 else { return }
        Outbox.shared.send(.init(table: "activity_events", op: .insert, rows: [[
            "user_id": .string(userID), "source": "app", "kind": .string(kind.rawValue), "subject": .string(subject.rawValue),
            "topic": .from(topic), "count": .number(Double(min(count, 1000))), "correct": .number(Double(min(correct, 1000))),
            "duration_sec": .number(Double(min(Int(seconds.rounded()), 14_400))),
        ]]))
    }
}

// MARK: - Free plan limits

/// Counted on the phone. Tutored students and subscribers have no limit.
/// Kept generous so the free app is genuinely useful.
enum Usage {
    static let freeCards = 40
    static let freeQuestions = 15

    private static var key: String { "g2m-usage-\(Dates.dayKey(Date()))" }

    static func today() -> (cards: Int, questions: Int) {
        let d = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        return (d["cards"] ?? 0, d["questions"] ?? 0)
    }

    static func add(cards: Int = 0, questions: Int = 0) {
        let t = today()
        UserDefaults.standard.set(["cards": t.cards + cards, "questions": t.questions + questions], forKey: key)
    }
}

// MARK: - Outbox

/// Progress made with no signal (on the bus, in a lesson) is kept on the phone
/// and sent when the app next has a connection, so nothing is lost.
@MainActor
final class Outbox {
    static let shared = Outbox()

    struct Job: Codable {
        enum Op: String, Codable { case insert, upsert }
        var table: String
        var op: Op
        var rows: [Row]
    }

    private let key = "g2m-outbox-v1"
    private var flushing = false

    private func read() -> [Job] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Job].self, from: data)) ?? []
    }

    private func write(_ jobs: [Job]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(Array(jobs.suffix(200))), forKey: key)
    }

    private func run(_ job: Job) async throws {
        let q = API.shared.from(job.table)
        switch job.op {
        case .insert: try await q.insert(job.rows)
        case .upsert: try await q.upsert(job.rows)
        }
    }

    /// Send now; if that fails, keep it for later.
    func send(_ job: Job) {
        guard !job.rows.isEmpty else { return }
        Task {
            do { try await run(job) } catch { write(read() + [job]) }
        }
    }

    func flush() async {
        guard !flushing else { return }
        let jobs = read()
        guard !jobs.isEmpty else { return }
        flushing = true
        defer { flushing = false }
        var left: [Job] = []
        for job in jobs {
            do {
                try await run(job)
            } catch let error as APIError where !error.isNetwork {
                // Rows the database refuses (e.g. too old) are dropped; network errors are kept.
            } catch {
                left.append(job)
            }
        }
        write(left)
    }
}

// MARK: - Practice time and streak

/// Minutes practised today, for the daily goal.
enum Minutes {
    private static var key: String { "g2m-minutes-\(Dates.dayKey(Date()))" }
    static var today: Double { UserDefaults.standard.double(forKey: key) }
    static func add(seconds: Double) {
        // A phone left open on one card shouldn't count as an hour of revision.
        UserDefaults.standard.set(today + min(seconds, 5400) / 60, forKey: key)
    }
}

/// The day streak, kept on the phone so screens can use it without waiting.
enum Streak {
    static var current: Int { UserDefaults.standard.integer(forKey: "g2m-streak") }

    static func set(_ n: Int, includesToday: Bool) {
        UserDefaults.standard.set(n, forKey: "g2m-streak")
        if includesToday { UserDefaults.standard.set(Dates.dayKey(Date()), forKey: "g2m-streak-day") }
    }

    /// Finishing the first round of the day adds a day straight away.
    static func practised() {
        guard UserDefaults.standard.string(forKey: "g2m-streak-day") != Dates.dayKey(Date()) else { return }
        set(current + 1, includesToday: true)
    }
}

/// Which parts of today's plan are finished. A round started from the plan
/// ticks its own row; rounds started elsewhere tick the matching kind.
enum PlanLog {
    /// The plan row the open round belongs to (set when it is opened).
    @MainActor static var current: String?
    private static var key: String { "g2m-plan-\(Dates.dayKey(Date()))" }
    static var done: Set<String> { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }

    @MainActor
    static func finish(_ kind: String) {
        UserDefaults.standard.set(Array(done.union([current ?? kind])), forKey: key)
        current = nil
        Streak.practised()
    }
}

// MARK: - Today's plan

/// Built from the student's own answers and what they said in onboarding,
/// never from a grade:
///   1. Flashcards: due again first, then new ones
///   2. Something for where they lose marks (calculations, long answers...)
///   3. Exam questions on their weakest topic
///   4. Mistakes to fix
struct PlanItem: Identifiable {
    var id: String
    var glyph: BrandGlyph
    var title: String
    var detail: String
    var subject: SubjectID?
    var route: Route
    var done: Bool
}

/// Questions on one topic whose latest answers were wrong.
struct RevisitGroup: Identifiable {
    var id: String { "\(subject.rawValue)-\(topic)" }
    var subject: SubjectID
    var topic: String
    var questionIDs: [String]
}

struct TodayPlan {
    var items: [PlanItem]
    var streak: Int
    var revisit: [RevisitGroup]
}

@MainActor
enum Planner {
    static func build(userID: String, profile: Profile?) async throws -> TodayPlan {
        struct Due: Decodable { var subject: String }
        struct Event: Decodable { var occurredAt: String }
        struct Attempt: Decodable { var questionId: String; var correct: Bool; var subject: String?; var topic: String?; var mistakeType: String? }
        let api = API.shared
        let since = Dates.iso(Date().addingTimeInterval(-40 * 86_400))
        async let topicsQ: [TopicStatus] = api.from("topic_status").select("*").eq("user_id", userID).fetch()
        async let dueQ: [Due] = api.from("card_progress").select("subject").eq("user_id", userID).lte("due_at", Dates.iso()).limit(1000).fetch()
        async let eventsQ: [Event] = api.from("activity_events").select("occurred_at").eq("user_id", userID).gte("occurred_at", since).neq("kind", "sign_in").fetch()
        async let attemptsQ: [Attempt] = api.from("question_attempts").select("question_id,correct,answered_at,subject,topic,mistake_type").eq("user_id", userID).order("answered_at", ascending: false).limit(300).fetch()
        let topics = try await topicsQ
        let due = (try? await dueQ) ?? []
        let events = (try? await eventsQ) ?? []
        let attempts = (try? await attemptsQ) ?? []

        let subjects = profile?.subjectIDs.isEmpty == false ? profile!.subjectIDs : [.maths, .chemistry]
        let studied = events.compactMap { Dates.parse($0.occurredAt) }
        let streak = streakDays(studied)
        Streak.set(streak, includesToday: studied.contains { Calendar.current.isDateInToday($0) })

        // Mistakes: the latest attempt at a question was wrong. Grouped by topic, newest first.
        var seen = Set<String>()
        var revisit: [RevisitGroup] = []
        var slips: [SubjectID: [String]] = [:]
        for a in attempts where !seen.contains(a.questionId) {
            seen.insert(a.questionId)
            guard !a.correct, let subject = a.subject.flatMap(SubjectID.init(rawValue:)), subject.hasQuestions else { continue }
            let topic = a.topic ?? subject.name
            if let i = revisit.firstIndex(where: { $0.subject == subject && $0.topic == topic }) {
                revisit[i].questionIDs.append(a.questionId)
            } else {
                revisit.append(RevisitGroup(subject: subject, topic: topic, questionIDs: [a.questionId]))
            }
            if a.mistakeType == MistakeType.careless.rawValue { slips[subject, default: []].append(a.questionId) }
        }

        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let log = PlanLog.done
        var items: [PlanItem] = []

        // 1. Flashcards
        let dueCounts = Dictionary(grouping: due.compactMap { SubjectID(rawValue: $0.subject) }.filter { subjects.contains($0) && $0.hasCards }, by: { $0 }).mapValues(\.count)
        let mostDue = dueCounts.max { $0.value < $1.value }
        if let subject = mostDue.flatMap({ $0.value >= 5 ? $0.key : nil }) ?? turn(subjects.filter(\.hasCards), profile: profile, day: day) {
            let count = dueCounts[subject] ?? 0
            let highYield = count == 0 && (profile?.aim == "mocks" || (profile?.examTarget ?? .gcse) != .gcse)
            items.append(PlanItem(
                id: "flashcards", glyph: .flashcards, title: "\(subject.name) flashcards",
                detail: count > 0 ? "\(count) due" : highYield ? "High-yield" : "New cards",
                subject: subject, route: .flashcards(subject, filter: highYield ? "hy" : nil), done: log.contains("flashcards")
            ))
        }

        // 2. Where they lose marks: one a day, taking turns
        if let focuses = profile?.focuses, !focuses.isEmpty {
            let focus = focuses[day % focuses.count]
            if let item = await focusItem(focus, subjects: subjects, profile: profile, userID: userID, day: day, slips: slips, done: log.contains("focus")) { items.append(item) }
        }

        // 3. Exam questions
        let weak = topics
            .filter { $0.status == .weak && $0.attempts.value > 0 && subjects.contains($0.subject) && $0.subject.hasQuestions }
            .min { ($0.accuracyPct?.value ?? 0) < ($1.accuracyPct?.value ?? 0) }
        if let subject = weak?.subject ?? turn(subjects.filter(\.hasQuestions), profile: profile, day: day + 1) {
            let hard = weak == nil && profile?.aim == "top_marks"
            items.append(PlanItem(
                id: "questions", glyph: .questions, title: weak?.topic ?? "\(subject.name) questions",
                detail: weak != nil ? "Weakest topic" : hard ? "Harder ones" : "10 mixed",
                subject: subject, route: .questions(subject, topic: weak?.topic, style: hard ? .hard : nil), done: log.contains("questions")
            ))
        }

        // 4. Mistakes
        if let first = revisit.first {
            let ids = revisit.filter { $0.subject == first.subject }.flatMap(\.questionIDs).prefix(10)
            items.append(PlanItem(
                id: "mistakes", glyph: .mistakes, title: "Fix \(ids.count) mistake\(ids.count == 1 ? "" : "s")", detail: first.subject.name,
                subject: first.subject, route: .questions(first.subject, ids: Array(ids)), done: false
            ))
        }
        return TodayPlan(items: items, streak: streak, revisit: revisit)
    }

    /// Consecutive days with any study, ending today or yesterday.
    private static func streakDays(_ dates: [Date]) -> Int {
        let calendar = Calendar.current
        let days = Set(dates.map { calendar.startOfDay(for: $0) })
        let today = calendar.startOfDay(for: Date())
        var streak = 0
        var d = days.contains(today) ? 0 : 1
        while d < 40, let day = calendar.date(byAdding: .day, value: -d, to: today), days.contains(day) {
            streak += 1
            d += 1
        }
        return streak
    }

    /// Whose turn it is today. The hardest-feeling subject comes round twice as often.
    private static func turn(_ subjects: [SubjectID], profile: Profile?, day: Int) -> SubjectID? {
        guard subjects.count > 1 else { return subjects.first }
        let ordered = subjects.sorted { (profile?.feel($0) ?? 0.5) < (profile?.feel($1) ?? 0.5) }
        let hardest = ordered[0]
        guard (profile?.feel(hardest) ?? 0.5) < 0.4 || profile?.aim == "catch_up" else { return ordered[day % ordered.count] }
        let cycle = ordered.dropFirst().flatMap { [hardest, $0] }
        return cycle[day % cycle.count]
    }

    private static func focusItem(_ focus: StudyFocus, subjects: [SubjectID], profile: Profile?, userID: String, day: Int, slips: [SubjectID: [String]], done: Bool) async -> PlanItem? {
        let cardSubject = turn(subjects.filter(\.hasCards), profile: profile, day: day + 1)
        let questionSubject = turn(subjects.filter(\.hasQuestions), profile: profile, day: day)
        func item(_ subject: SubjectID, _ title: String, _ route: Route) -> PlanItem {
            PlanItem(id: "focus", glyph: focus.glyph, title: title, detail: subject.name, subject: subject, route: route, done: done)
        }
        switch focus {
        case .forgetting:
            guard let s = cardSubject else { return nil }
            // A spec point they've started but not secured, otherwise the next one.
            let nodes = await SpecPathData.build(subject: s, profile: profile, userID: userID).flatMap(\.nodes).filter { !$0.done }
            let pick = nodes.first { $0.started } ?? nodes.first
            guard let pick, case let .chapter(topic, chapter) = pick.kind else { return nil }
            return item(s, "Brain dump: \(pick.title)", .brainDump(s, topic: topic, chapter: chapter))
        case .calculations:
            if subjects.contains(.maths), day % 2 == 0 || cardSubject == nil { return item(.maths, "Calculations", .questions(.maths, style: .accuracy)) }
            return cardSubject.map { item($0, focus.fix, .flashcards($0, filter: "ma")) }
        case .long:
            return cardSubject.map { item($0, focus.fix, .flashcards($0, filter: "long")) }
        case .technique:
            return questionSubject.map { item($0, focus.fix, .questions($0, style: .hard)) }
        case .careless:
            // Their own slips first; if there are none, a round where accuracy is everything.
            if let (s, ids) = slips.first(where: { !$0.value.isEmpty }) { return item(s, "Redo your slips", .questions(s, ids: Array(ids.prefix(10)))) }
            return questionSubject.map { item($0, "Accuracy round", .questions($0, style: .accuracy)) }
        }
    }
}
