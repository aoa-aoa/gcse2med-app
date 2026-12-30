import SwiftUI

struct QuestionSessionView: View {
    let subject: SubjectID
    var topic: String? = nil
    var ids: [String]? = nil
    var style: QuestionStyle? = nil

    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private static let round = 10

    @State private var all: [Question] = []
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
                    SessionDoneView(
                        right: right,
                        total: max(1, results.count),
                        note: deck.isEmpty ? "No questions here for your tier yet." : results.count > right ? "\(results.count - right) added to your mistake bank" : "Nothing to fix",
                        onAgain: deck.isEmpty ? nil : { start(currentTopic) },
                        onClose: { dismiss() }
                    )
                } else {
                    Screen(background: Palette.wash(subject)) {
                        SessionBar(done: index, total: deck.count, color: Palette.subject(subject)) { dismiss() }
                        QuestionView(q: deck[index], onDone: done).id("\(deck[index].id)-\(index)")
                    }
                }
            } else {
                LoadingView()
            }
        }
        .task { if !loaded { await load() } }
    }

    private func load() async {
        do {
            let content = ContentStore.shared
            all = try await content.questions(subject, profile: auth.profile)
            if let ids, !ids.isEmpty {
                // The mistake bank: these exact questions, whatever the tier.
                let bank = try await content.allQuestions(subject)
                let picked = ids.compactMap { id in bank.first { $0.id == id } }
                if !picked.isEmpty { deck = picked; started = Date() }
            }
            if deck == nil { start(topic?.isEmpty == false ? topic : nil) }
            loaded = true
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't load the questions."
        }
    }

    private func pick(_ topic: String?) -> [Question] {
        var pool = topic.map { t in all.filter { $0.topic == t } } ?? all
        if let style {
            let picked = pool.filter(style.matches)
            if !picked.isEmpty { pool = picked }
        }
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
            Practice.recordQuestion(userID: uid, subject: subject, questionID: q.id, topic: q.topic, correct: r.correct, confident: nil, mistake: r.mistake)
        }
        Usage.add(questions: 1)
        results.append(r)
        let limitHit = !auth.fullAccess && Usage.today().questions >= Usage.freeQuestions
        if index + 1 >= deck.count || limitHit {
            let seconds = Date().timeIntervalSince(started)
            Minutes.add(seconds: seconds)
            if let uid = auth.userID {
                Practice.recordSession(userID: uid, kind: .questions, subject: subject, count: results.count, correct: results.filter(\.correct).count, seconds: seconds, topic: currentTopic)
            }
            PlanLog.finish("questions")
            if limitHit && index + 1 < deck.count { router.open(.plans) }
            finished = true
        } else {
            index += 1
        }
    }
}
