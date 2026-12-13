import SwiftUI

/// First-run setup. Nothing here asks for or shows a grade: students say how
/// each subject feels and where they lose marks, then a short check on real
/// questions builds their first weak-spot map.
struct OnboardingView: View {
    @Environment(AuthStore.self) private var auth

    private enum Step: Int, CaseIterable { case year, board, subjects, papers, feel, marks, routine, check, map, code, reminders, ready }
    private enum Feel: String { case shaky, ok, strong }

    private static let subjects: [(SubjectID, String)] = [(.maths, "➗"), (.biology, "🧬"), (.chemistry, "🧪"), (.physics, "⚡"), (.english, "📖")]
    private static let markLoss: [(id: String, emoji: String, title: String, sub: String)] = [
        ("forgetting", "🧠", "Forgetting content", "I knew it once, then it's gone"),
        ("calculations", "🧮", "Calculations", "Units, rearranging, rounding"),
        ("long", "✍️", "Long answers", "6-markers and explain questions"),
        ("technique", "🎯", "Exam technique", "Not answering what's asked"),
        ("careless", "⚡", "Careless slips", "Misreading, missed steps"),
    ]

    @State private var step: Step = .year
    @State private var year: Int?
    @State private var board: Board?
    @State private var subjects: [SubjectID] = []
    @State private var mathsTier = "higher"
    @State private var route = "combined"
    @State private var sciTier = "H"
    @State private var feel: [SubjectID: Feel] = [:]
    @State private var marks: [String] = []
    @State private var examDate: String? = "2027-05-10"
    @State private var goal = 20
    @State private var reminder = "17:30"
    @State private var code = ""
    @State private var codeMsg: (ok: Bool, text: String)?
    @State private var busy = false
    @State private var error: String?
    @State private var started = false

    @State private var quiz: [Question] = []
    @State private var quizLoading = false
    @State private var qi = 0
    @State private var results: [(result: QuestionResult, topic: String)] = []
    @State private var checkStarted = Date()

    var body: some View {
        Screen {
            HStack(spacing: Space.sm) {
                Header(onBack: back).fixedSize()
                ProgressBar(value: Double(step.rawValue + 1) / Double(Step.allCases.count))
                Txt("\(step.rawValue + 1)/\(Step.allCases.count)", .caption, color: Palette.slate)
            }
            if let error { Banner(tone: .red, text: error) }
            content
        } footer: {
            footer
        }
        .onAppear {
            guard !started, let p = auth.profile else { return }
            started = true
            year = p.yearGroup
            board = p.examBoard.flatMap(Board.init(rawValue:))
            subjects = p.subjectIDs
        }
        .animation(.easeOut(duration: 0.15), value: step)
    }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch step {
        case .year:
            Txt("Hi \(auth.profile?.firstName ?? "there"). Which year are you in?", .title)
            Txt("So we show the right content and the right exam dates.", .body, color: Palette.slate)
            ForEach([9, 10, 11], id: \.self) { y in OptionRow(title: "Year \(y)", selected: year == y) { year = y } }
            OptionRow(title: "Resitting or Year 12", selected: year == 12) { year = 12 }
        case .board:
            Txt("Which exam board?", .title)
            Txt("Check your school's website or ask a teacher. You can change it later.", .body, color: Palette.slate)
            ForEach(Board.allCases, id: \.self) { b in OptionRow(title: b.name, selected: board == b) { board = b } }
            OptionRow(title: "Not sure yet", subtitle: "We'll use AQA until you change it", selected: board == nil) { board = nil }
        case .subjects:
            Txt("Which subjects are you revising?", .title)
            Txt("Pick all that apply.", .body, color: Palette.slate)
            ForEach(Self.subjects, id: \.0) { s, emoji in
                OptionRow(title: s.name, subtitle: s == .english ? "Lessons only for now" : nil, selected: subjects.contains(s), emoji: emoji, multi: true) { toggle(&subjects, s) }
            }
        case .papers:
            Txt("Which papers do you sit?", .title)
            Txt("This only changes which questions you see. Not sure? Pick Higher and change it later.", .body, color: Palette.slate)
            if subjects.contains(.maths) {
                Txt("Maths", .heading)
                HStack(spacing: Space.xs) {
                    Chip(label: "Foundation", selected: mathsTier == "foundation") { mathsTier = "foundation" }
                    Chip(label: "Higher", selected: mathsTier == "higher") { mathsTier = "higher" }
                }
            }
            if subjects.contains(where: \.hasCards) {
                Txt("Science", .heading)
                OptionRow(title: "Combined Science", subtitle: "Two GCSEs covering all three sciences", selected: route == "combined") { route = "combined" }
                OptionRow(title: "Separate sciences", subtitle: "Biology, Chemistry and Physics as three GCSEs", selected: route == "triple") { route = "triple" }
                HStack(spacing: Space.xs) {
                    Chip(label: "Foundation", selected: sciTier == "F") { sciTier = "F" }
                    Chip(label: "Higher", selected: sciTier == "H") { sciTier = "H" }
                }
            }
        case .feel:
            Txt("How does each subject feel right now?", .title)
            Txt("Be honest. This only decides where we test you first.", .body, color: Palette.slate)
            ForEach(subjects) { s in
                CardBox {
                    Flow(spacing: Space.sm) {
                        Txt(s.name, .bodyStrong).frame(minWidth: 100, alignment: .leading)
                        HStack(spacing: Space.xs) {
                            ForEach([Feel.shaky, .ok, .strong], id: \.self) { f in
                                Chip(label: f == .ok ? "OK" : f.rawValue.capitalized, selected: feel[s] == f) { feel[s] = f }
                            }
                        }
                    }
                }
            }
        case .marks:
            Txt("Where do you lose the most marks?", .title)
            Txt("Pick all that sound like you. We'll check with real questions.", .body, color: Palette.slate)
            ForEach(Self.markLoss, id: \.id) { m in
                OptionRow(title: m.title, subtitle: m.sub, selected: marks.contains(m.id), emoji: m.emoji, multi: true) { toggle(&marks, m.id) }
            }
        case .routine:
            Txt("Set your routine", .title)
            Txt("When is your first exam?", .heading)
            Flow {
                Chip(label: "May 2027", selected: examDate == "2027-05-10") { examDate = "2027-05-10" }
                Chip(label: "May 2028", selected: examDate == "2028-05-08") { examDate = "2028-05-08" }
                Chip(label: "Nov resit", selected: examDate == "2027-11-02") { examDate = "2027-11-02" }
                Chip(label: "Not sure", selected: examDate == nil) { examDate = nil }
            }
            Txt("Daily goal", .heading)
            Flow {
                ForEach([10, 20, 30, 45], id: \.self) { m in Chip(label: "\(m) min", selected: goal == m) { goal = m } }
            }
            Txt("Reminder time", .heading)
            Flow {
                ForEach(["16:00", "17:30", "19:00", "20:30"], id: \.self) { t in Chip(label: t, selected: reminder == t) { reminder = t } }
            }
            CardBox(tone: .ink) {
                Txt("\(goal) minutes a day is enough to work through a weak topic every few days. You can change this any time.", .body, color: Palette.white)
            }
        case .check:
            if !quiz.isEmpty, qi < quiz.count {
                Txt("QUICK CHECK · \(checkSubject.name.uppercased()) · \(qi + 1) OF \(quiz.count)", .caption, color: Palette.slate)
                ProgressBar(value: Double(qi + 1) / Double(quiz.count))
                QuestionView(q: quiz[qi], onDone: answer).id("\(quiz[qi].id)-\(qi)")
            } else if quizLoading {
                Txt("Loading questions…")
            } else {
                Txt("The quick check needs an internet connection. Skip it for now: your map fills in as you practise.")
            }
        case .map:
            let right = results.filter(\.result.correct).count
            Txt("Your \(checkSubject.name) starting map", .title)
            Txt(results.isEmpty ? "Answer questions in Practise and your map fills in." : "\(right) of \(results.count) right. This isn't a grade. It shows which topics to fix first, and it gets sharper as you practise.", .body, color: Palette.slate)
            ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                CardBox {
                    HStack(spacing: Space.sm) {
                        Circle().fill(r.result.correct ? Palette.green : Palette.red).frame(width: 12, height: 12)
                        Txt(r.topic, .bodyStrong).frame(maxWidth: .infinity, alignment: .leading)
                        Txt(r.result.correct ? "Looks OK" : "Fix first", .small, color: Palette.slate)
                    }
                }
            }
        case .code:
            Txt("Have lessons with GCSE2MED?", .title)
            Txt("Enter the code from your tutor to see your timetable, message your tutor and hand in work. No code? Skip this.", .body, color: Palette.slate)
            Field(label: "Class code", text: Binding(get: { code }, set: { code = $0.uppercased() }), placeholder: "G2M-XXXX-XXXX", capitalization: .characters, autocorrect: false)
            if let codeMsg { Banner(tone: codeMsg.ok ? .green : .red, text: codeMsg.text) }
        case .reminders:
            Txt("Get reminders?", .title)
            Txt("A nudge at \(reminder) to keep your streak, a reminder before each lesson, and a message when your tutor replies or marks your work.", .body, color: Palette.slate)
        case .ready:
            Txt("You're set up.", .display)
            Txt("Every day, Today shows a short plan built from your weak spots: a few flashcards, a few questions, and any mistakes due again.", .body, color: Palette.slate)
            CardBox(tone: .highlight) {
                Txt("We never predict grades.", .bodyStrong)
                Txt("We show what you've actually got right, topic by topic, so you know exactly what to fix next.")
            }
        }
    }

    @ViewBuilder private var footer: some View {
        switch step {
        case .year: AppButton("Continue", disabled: year == nil, action: next)
        case .subjects: AppButton("Continue", disabled: subjects.isEmpty, action: next)
        case .routine:
            AppButton("Continue to a quick check", loading: busy) {
                Task { if await saveBasics() { go(.check); await buildQuiz() } }
            }
        case .check: AppButton("Skip the check", tone: .ghost) { go(.map) }
        case .code:
            if codeMsg?.ok == true {
                AppButton("Continue", action: next)
            } else {
                let has = !code.trimmingCharacters(in: .whitespaces).isEmpty
                AppButton(has ? "Join my class" : "Skip", tone: has ? .primary : .secondary, loading: busy, action: redeem)
                if has { AppButton("Skip", tone: .ghost, action: next) }
            }
        case .reminders:
            AppButton("Allow reminders", icon: "bell") {
                Task {
                    if await Push.register(ask: true) == .ok {
                        await Push.saveToken()
                        await Push.scheduleDailyReminder(at: reminder)
                    }
                    next()
                }
            }
            AppButton("Not now", tone: .ghost, action: next)
        case .ready: AppButton("Start revising", tone: .highlight, loading: busy, action: finish)
        default: AppButton("Continue", action: next)
        }
    }

    // MARK: Actions

    /// The quick check uses the subject that feels weakest (that has questions).
    private var checkSubject: SubjectID {
        let order: [Feel] = [.shaky, .ok, .strong]
        let qs = subjects.filter(\.hasQuestions)
        return qs.enumerated().sorted { a, b in
            let fa = order.firstIndex(of: feel[a.element] ?? .ok)!, fb = order.firstIndex(of: feel[b.element] ?? .ok)!
            return fa != fb ? fa < fb : a.offset < b.offset
        }.first?.element ?? .maths
    }

    private func go(_ s: Step) {
        error = nil
        step = s
    }

    private func next() { go(Step(rawValue: min(step.rawValue + 1, Step.allCases.count - 1)) ?? .ready) }

    private func back() {
        if step.rawValue > 0 { go(Step(rawValue: step.rawValue - 1)!) } else { Task { await auth.signOut() } }
    }

    private func toggle<T: Equatable>(_ list: inout [T], _ value: T) {
        if let i = list.firstIndex(of: value) { list.remove(at: i) } else { list.append(value) }
    }

    private func saveBasics() async -> Bool {
        busy = true
        var onboarding = auth.profile?.onboarding ?? [:]
        onboarding["scienceTier"] = .string(sciTier)
        onboarding["feel"] = .object(Dictionary(uniqueKeysWithValues: feel.map { ($0.key.rawValue, JSONValue.string($0.value.rawValue)) }))
        onboarding["markLoss"] = .from(marks)
        onboarding["checkSubject"] = .string(checkSubject.rawValue)
        let err = await auth.updateProfile([
            "year_group": .from(year),
            "exam_board": .from(board?.rawValue),
            "subjects": .from(subjects.map(\.rawValue)),
            "maths_tier": .string(mathsTier),
            "science_route": .string(route),
            "first_exam_date": .from(examDate),
            "daily_goal_minutes": .number(Double(goal)),
            "reminder_time": .string(reminder),
            "onboarding": .object(onboarding),
        ])
        busy = false
        error = err
        return err == nil
    }

    /// One question from each of five different topics, easier ones first.
    private func buildQuiz() async {
        quizLoading = true
        defer { quizLoading = false }
        let pool = ((try? await ContentStore.shared.questions(checkSubject, profile: auth.profile)) ?? []).filter { $0.level != "Hard" }.shuffled()
        var seen = Set<String>()
        quiz = Array(pool.filter { seen.insert($0.topic).inserted }.prefix(5))
        qi = 0
        results = []
        checkStarted = Date()
    }

    private func answer(_ r: QuestionResult) {
        let q = quiz[qi]
        if let uid = auth.userID {
            Practice.recordQuestion(userID: uid, subject: checkSubject, questionID: q.id, topic: q.topic, correct: r.correct, confident: r.confident, mistake: r.mistake)
        }
        results.append((r, q.topic))
        if qi + 1 < quiz.count {
            qi += 1
        } else {
            if let uid = auth.userID {
                Practice.recordSession(userID: uid, kind: .questions, subject: checkSubject, count: results.count, correct: results.filter(\.result.correct).count, seconds: Date().timeIntervalSince(checkStarted))
            }
            go(.map)
        }
    }

    private func redeem() {
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 6 else { return next() }
        busy = true
        Task {
            let res = try? await API.shared.rpc("redeem_join_code", ["p_code": .string(trimmed)], as: RedeemResult.self)
            busy = false
            guard let res, res.ok else {
                codeMsg = (false, res?.error ?? "That code is not valid.")
                return
            }
            codeMsg = (true, res.kind == "tutor_invite" ? "You're set up as a tutor." : "You've joined \(res.className ?? "your class").")
        }
    }

    private func finish() {
        busy = true
        Task {
            let err = await auth.updateProfile(["onboarded_at": .string(Dates.iso())])
            await auth.refresh()
            busy = false
            if let err { error = err }
            // Once onboarded_at is set, the app switches to Today by itself.
        }
    }
}
