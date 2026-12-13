import SwiftUI

struct FlashcardSessionView: View {
    let subject: SubjectID
    var topic: String? = nil
    var due = false

    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private struct Mode: Equatable { var topic: String?; var due = false }
    private static let round = 15

    @State private var all: [Flashcard] = []
    @State private var topics: [FlashcardTopic] = []
    @State private var states: [String: CardState]?
    @State private var mode: Mode?
    @State private var deck: [Flashcard] = []
    @State private var index = 0
    @State private var right = 0
    @State private var finished = false
    @State private var started = Date()
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                Screen {
                    Header(title: "\(subject.name) flashcards")
                    Banner(tone: .red, text: error)
                } footer: {
                    AppButton("Try again") { self.error = nil; Task { await load() } }
                }
            } else if let states {
                if mode == nil {
                    picker(states)
                } else if finished || deck.isEmpty {
                    SessionDoneView(
                        right: right,
                        total: max(1, min(deck.count, index + 1)),
                        lines: deck.isEmpty ? ["No cards here for your course yet. Try another topic."] : ["Cards you missed come back tomorrow. Ones you knew come back in a few days.", "Your progress is saved to your account, so it shows on the website too."],
                        onAgain: deck.isEmpty ? nil : { build(mode!) },
                        onClose: { dismiss() }
                    )
                } else {
                    session
                }
            } else {
                LoadingView()
            }
        }
        .task { if states == nil { await load() } }
    }

    private var session: some View {
        let card = deck[index]
        let title = topics.first { $0.key == card.topic }?.title ?? card.topic
        return Screen {
            Header(title: subject.name) { Txt("\(index + 1)/\(deck.count)", .caption, color: Palette.slate) }
            ProgressBar(value: Double(index + 1) / Double(deck.count))
            Flow(spacing: Space.xs) {
                Tag(label: title, tone: .blue)
                if card.highYield { Tag(label: "High-yield", tone: .highlight) }
            }
            CardView(card: card, onDone: done).id(card.id)
        }
    }

    private func picker(_ states: [String: CardState]) -> some View {
        let dueCount = all.filter { states[$0.id]?.isDue == true }.count
        return Screen {
            Header(title: "\(subject.name) flashcards")
            CardBox(spacing: 0) {
                RowView(icon: "shuffle", title: "Mixed round", subtitle: "\(Self.round) cards from every topic") { build(Mode()) }
                Rule()
                RowView(icon: "clock", title: "Due again", subtitle: dueCount > 0 ? "\(dueCount) cards you're about to forget" : "Nothing due right now", onPress: dueCount > 0 ? { build(Mode(due: true)) } : nil)
            }
            Txt("Topics", .heading)
            CardBox(spacing: 0) {
                let shown = topics.filter { t in all.contains { $0.topic == t.key } }
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, t in
                    let cards = all.filter { $0.topic == t.key }
                    let known = cards.filter { (states[$0.id]?.box ?? 0) >= 3 }.count
                    VStack(spacing: 0) {
                        if i > 0 { Rule() }
                        RowView(title: t.title, subtitle: "\(t.section) · \(known) of \(cards.count) known") { build(Mode(topic: t.key)) }
                        ProgressBar(value: Double(known) / Double(max(1, cards.count)), height: 4).padding(.bottom, Space.xs)
                    }
                }
                if shown.isEmpty { Txt("No flashcards for your course yet.", .small, color: Palette.slate).padding(.vertical, Space.sm) }
            }
        }
    }

    private func load() async {
        do {
            let content = ContentStore.shared
            all = try await content.cards(subject, profile: auth.profile)
            topics = try await content.flashcardTopics(subject, board: auth.profile?.board ?? .aqa)
            var loaded: [String: CardState] = [:]
            if let uid = auth.userID { loaded = await Practice.loadCardStates(userID: uid, subject: subject) }
            states = loaded
            if let topic, !topic.isEmpty { build(Mode(topic: topic)) } else if due { build(Mode(due: true)) }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't load the flashcards."
        }
    }

    private func build(_ m: Mode) {
        guard let states else { return }
        mode = m
        let pool = m.topic.map { t in all.filter { $0.topic == t } } ?? all
        let dueCards = pool.filter { states[$0.id]?.isDue == true }
        let dueIDs = Set(dueCards.map(\.id))
        let fresh = pool.filter { states[$0.id] == nil }.shuffled()
        let rest = pool.filter { states[$0.id] != nil && !dueIDs.contains($0.id) }.shuffled()
        let ordered = m.due ? dueCards.shuffled() + fresh : dueCards.shuffled() + fresh + rest
        deck = Array(ordered.prefix(Self.round))
        index = 0
        right = 0
        finished = false
        started = Date()
    }

    private func done(_ correct: Bool) {
        let card = deck[index]
        let next = Practice.next(states?[card.id], correct: correct)
        states?[card.id] = next
        if let uid = auth.userID {
            Practice.recordCard(userID: uid, subject: subject, cardID: card.id, topic: card.topic, state: next, correct: correct)
        }
        Usage.add(cards: 1)
        if correct { right += 1 }
        let limitHit = !auth.fullAccess && Usage.today().cards >= Usage.freeCards
        if index + 1 >= deck.count || limitHit {
            if let uid = auth.userID {
                Practice.recordSession(userID: uid, kind: .flashcards, subject: subject, count: index + 1, correct: right, seconds: Date().timeIntervalSince(started), topic: mode?.topic)
            }
            if limitHit && index + 1 < deck.count { router.open(.plans) }
            finished = true
        } else {
            index += 1
        }
    }
}

struct QuestionSessionView: View {
    let subject: SubjectID
    var topic: String? = nil
    var ids: [String]? = nil

    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private static let round = 10

    @State private var all: [Question] = []
    @State private var topicOrder: [String] = []
    @State private var stats: [String: TopicStatus] = [:]
    @State private var loaded = false
    @State private var deck: [Question]?
    @State private var index = 0
    @State private var results: [QuestionResult] = []
    @State private var finished = false
    @State private var started = Date()
    @State private var currentTopic: String?
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                Screen {
                    Header(title: "\(subject.name) questions")
                    Banner(tone: .red, text: error)
                } footer: {
                    AppButton("Try again") { self.error = nil; Task { await load() } }
                }
            } else if !loaded {
                LoadingView()
            } else if let deck {
                if finished || deck.isEmpty {
                    let right = results.filter(\.correct).count
                    let sureWrong = results.filter { !$0.correct && $0.confident == true }.count
                    SessionDoneView(
                        right: right,
                        total: max(1, results.count),
                        lines: deck.isEmpty ? ["No questions here for your tier yet. Try another topic."] : [
                            sureWrong > 0 ? "\(sureWrong) you were sure about but got wrong. Those come back first in your mistake bank." : "No sure-but-wrong answers. Nice.",
                            results.count - right > 0 ? "\(results.count - right) wrong answers are in your mistake bank to fix." : "Nothing to fix from this round.",
                        ],
                        onAgain: deck.isEmpty ? nil : { start(currentTopic) },
                        onClose: { dismiss() }
                    )
                } else {
                    Screen {
                        Header(title: subject.name) { Txt("\(index + 1)/\(deck.count)", .caption, color: Palette.slate) }
                        ProgressBar(value: Double(index + 1) / Double(deck.count))
                        QuestionView(q: deck[index], onDone: done).id("\(deck[index].id)-\(index)")
                    }
                }
            } else {
                picker
            }
        }
        .task { if !loaded { await load() } }
    }

    private var picker: some View {
        let topics = topicOrder.filter { t in all.contains { $0.topic == t } }
        return Screen {
            Header(title: "\(subject.name) questions")
            CardBox(spacing: 0, onPress: { start(nil) }) {
                RowView(icon: "shuffle", title: "Mixed round", subtitle: "\(Self.round) questions across every topic") { Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.slate) }
            }
            Txt("Pick a topic", .heading)
            CardBox(spacing: 0) {
                ForEach(Array(topics.enumerated()), id: \.element) { i, t in
                    let s = stats[t]
                    let label = s?.status == .weak ? "Weak spot" : s?.status == .secure ? "Secure" : (s?.attempts.value ?? 0) > 0 ? "Getting there" : "Not started"
                    VStack(spacing: 0) {
                        if i > 0 { Rule() }
                        RowView(title: t, subtitle: "\(all.filter { $0.topic == t }.count) questions · \(label)", tint: s?.status == .weak ? Palette.red : Palette.ink) { start(t) }
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            let content = ContentStore.shared
            all = try await content.questions(subject, profile: auth.profile)
            topicOrder = try await content.questionTopics(subject)
            if let uid = auth.userID {
                let rows: [TopicStatus] = (try? await API.shared.from("topic_status").select("*").eq("user_id", uid).eq("subject", subject.rawValue).fetch()) ?? []
                stats = Dictionary(rows.map { ($0.topic, $0) }, uniquingKeysWith: { a, _ in a })
            }
            if let ids, !ids.isEmpty {
                // The mistake bank: these exact questions, whatever the tier.
                let bank = try await content.allQuestions(subject)
                let picked = ids.compactMap { id in bank.first { $0.id == id } }
                if !picked.isEmpty { deck = picked; started = Date() }
            } else if let topic, !topic.isEmpty {
                start(topic)
            }
            loaded = true
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't load the questions."
        }
    }

    private func pick(_ topic: String?) -> [Question] {
        let pool = topic.map { t in all.filter { $0.topic == t } } ?? all
        let round = Array(pool.shuffled().prefix(Self.round))
        return topic == nil ? round : round.sorted { $0.levelOrder < $1.levelOrder }
    }

    private func start(_ topic: String?) {
        currentTopic = topic
        deck = pick(topic)
        index = 0
        results = []
        finished = false
        started = Date()
    }

    private func done(_ r: QuestionResult) {
        guard let deck else { return }
        let q = deck[index]
        if let uid = auth.userID {
            Practice.recordQuestion(userID: uid, subject: subject, questionID: q.id, topic: q.topic, correct: r.correct, confident: r.confident, mistake: r.mistake)
        }
        Usage.add(questions: 1)
        results.append(r)
        let limitHit = !auth.fullAccess && Usage.today().questions >= Usage.freeQuestions
        if index + 1 >= deck.count || limitHit {
            if let uid = auth.userID {
                Practice.recordSession(userID: uid, kind: .questions, subject: subject, count: results.count, correct: results.filter(\.correct).count, seconds: Date().timeIntervalSince(started), topic: currentTopic)
            }
            if limitHit && index + 1 < deck.count { router.open(.plans) }
            finished = true
        } else {
            index += 1
        }
    }
}
