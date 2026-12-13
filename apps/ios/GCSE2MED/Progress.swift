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

    static func recordCard(userID: String, subject: SubjectID, cardID: String, topic: String, state: CardState, correct: Bool) {
        Outbox.shared.send(.init(table: "card_progress", op: .upsert, rows: [[
            "user_id": .string(userID), "subject": .string(subject.rawValue), "card_id": .string(cardID), "topic": .string(topic),
            "box": .number(Double(state.box)), "reviews": .number(Double(state.reviews)), "lapses": .number(Double(state.lapses)),
            "last_result": .string(correct ? "good" : "again"), "due_at": .string(state.dueAt), "updated_at": .string(Dates.iso()),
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

// MARK: - Today's plan

/// Built from the student's own weak spots, never from a grade:
///   1. Flashcards due again (spaced repetition), or new cards in a weak topic
///   2. Questions on the weakest topic
///   3. Mistakes to fix (wrong answers not yet put right)
struct PlanItem: Identifiable {
    enum Kind { case cards, questions, mistakes }
    var id: String
    var kind: Kind
    var title: String
    var detail: String
    var subject: SubjectID?
    var topic: String?
    var done: Bool
}

struct TodayPlan {
    var items: [PlanItem]
    var topics: [TopicStatus]
    var streak: Int
}

@MainActor
enum Planner {
    static func build(userID: String, profile: Profile?) async throws -> TodayPlan {
        struct Due: Decodable { var subject: String }
        struct Event: Decodable { var occurredAt: String; var kind: String; var count: Flex? }
        struct Attempt: Decodable { var questionId: String; var correct: Bool }
        let api = API.shared
        let since = Dates.iso(Date().addingTimeInterval(-40 * 86_400))
        async let topicsQ: [TopicStatus] = api.from("topic_status").select("*").eq("user_id", userID).fetch()
        async let dueQ: [Due] = api.from("card_progress").select("subject").eq("user_id", userID).lte("due_at", Dates.iso()).limit(200).fetch()
        async let eventsQ: [Event] = api.from("activity_events").select("occurred_at,kind,count").eq("user_id", userID).gte("occurred_at", since).neq("kind", "sign_in").fetch()
        async let attemptsQ: [Attempt] = api.from("question_attempts").select("question_id,correct,answered_at").eq("user_id", userID).order("answered_at", ascending: false).limit(300).fetch()
        let topics = try await topicsQ
        let due = (try? await dueQ) ?? []
        let events = (try? await eventsQ) ?? []
        let attempts = (try? await attemptsQ) ?? []

        let subjects = profile?.subjectIDs.isEmpty == false ? profile!.subjectIDs : [.maths, .chemistry]
        let weak = topics
            .filter { $0.status == .weak && $0.attempts.value > 0 && subjects.contains($0.subject) }
            .sorted { ($0.accuracyPct?.value ?? 0) < ($1.accuracyPct?.value ?? 0) }
        let calendar = Calendar.current
        let eventDays = events.compactMap { Dates.parse($0.occurredAt) }
        func doneToday(_ kind: String) -> Bool {
            events.contains { $0.kind == kind && Dates.parse($0.occurredAt).map(calendar.isDateInToday) == true }
        }

        // Streak: consecutive days with any study, ending today or yesterday.
        let days = Set(eventDays.map { calendar.startOfDay(for: $0) })
        let today = calendar.startOfDay(for: Date())
        var streak = 0
        var d = days.contains(today) ? 0 : 1
        while d < 40, let day = calendar.date(byAdding: .day, value: -d, to: today), days.contains(day) {
            streak += 1
            d += 1
        }

        // Mistakes: the latest attempt at a question was wrong.
        var latest: [String: Bool] = [:]
        for a in attempts where latest[a.questionId] == nil { latest[a.questionId] = a.correct }
        let mistakes = latest.values.filter { !$0 }.count

        let cardSubject = subjects.first(where: \.hasCards)
        let qSubject = weak.first(where: { $0.subject.hasQuestions })?.subject ?? subjects.first(where: \.hasQuestions) ?? .maths
        let weakTopic = weak.first { $0.subject == qSubject }

        var items: [PlanItem] = []
        if let cardSubject {
            let dueCount = due.count
            let doneCards = doneToday("flashcards")
            items.append(PlanItem(
                id: "cards", kind: .cards,
                title: doneCards ? "Flashcards done" : dueCount > 0 ? "\(min(dueCount, 20)) flashcards due" : "Flashcards: \(cardSubject.name)",
                detail: doneCards ? (dueCount > 0 ? "\(dueCount) to try again. Tap for another round" : "Tap for another round") : dueCount > 0 ? "Cards you're about to forget" : "A short mixed round",
                subject: cardSubject, topic: nil, done: doneCards
            ))
        }
        items.append(PlanItem(
            id: "questions", kind: .questions,
            title: weakTopic.map { "Questions: \($0.topic)" } ?? "Exam questions",
            detail: weakTopic == nil ? "Ten mixed questions" : "Your weakest topic",
            subject: qSubject, topic: weakTopic?.topic, done: doneToday("questions")
        ))
        if mistakes > 0 {
            items.append(PlanItem(id: "mistakes", kind: .mistakes, title: "Fix \(min(mistakes, 10)) mistake\(mistakes == 1 ? "" : "s")", detail: "Questions you got wrong, again", subject: nil, topic: nil, done: false))
        }
        return TodayPlan(items: items, topics: topics, streak: streak)
    }
}
