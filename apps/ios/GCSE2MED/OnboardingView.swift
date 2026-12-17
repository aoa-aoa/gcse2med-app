import SwiftUI

/// First-run setup. Nothing here asks for or shows a grade. Students pick their
/// subjects (with paper and how each one feels, all on one page), say where
/// they lose marks and what they're aiming for, then set a routine. There is
/// no quiz here: questions live in the app.
struct OnboardingView: View {
    @Environment(AuthStore.self) private var auth

    private enum Step: Int, CaseIterable { case year, board, subjects, marks, aim, routine, code, reminders, ready }

    private static let subjects: [(SubjectID, String)] = [(.maths, "➗"), (.biology, "🧬"), (.chemistry, "🧪"), (.physics, "⚡"), (.english, "📖")]
    private static let markLoss: [(id: String, emoji: String, title: String)] = [
        ("forgetting", "🧠", "Forgetting content"),
        ("calculations", "🧮", "Calculations"),
        ("long", "✍️", "Long answers"),
        ("technique", "🎯", "Exam technique"),
        ("careless", "⚡", "Careless slips"),
    ]
    private static let aims: [(id: String, emoji: String, title: String)] = [
        ("catch_up", "🧩", "Catch up on topics I've missed"),
        ("mocks", "📝", "Get ready for my mocks"),
        ("top_marks", "🚀", "Push for the top marks"),
        ("consistent", "📅", "Revise a bit every day"),
    ]

    @State private var step: Step = .year
    @State private var year: Int?
    @State private var board: Board?
    @State private var subjects: [SubjectID] = []
    @State private var mathsTier = "higher"
    @State private var route = "combined"
    @State private var sciTier = "H"
    /// How each subject feels, 1 (very hard) to 5 (very easy).
    @State private var feel: [SubjectID: Int] = [:]
    @State private var marks: [String] = []
    @State private var aim: String?
    @State private var examDate: String? = "2027-05-10"
    @State private var goal = 20
    @State private var reminder = "17:30"
    @State private var code = ""
    @State private var codeMsg: (ok: Bool, text: String)?
    @State private var busy = false
    @State private var error: String?
    @State private var started = false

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
            Txt("Tap a subject to add it, then tell us your paper and how it feels.", .body, color: Palette.slate)
            ForEach(Self.subjects, id: \.0) { s, emoji in
                SubjectCard(subject: s, emoji: emoji, selected: subjects.contains(s), onToggle: { toggleSubject(s) }) {
                    subjectDetails(s)
                }
            }
        case .marks:
            Txt("Where do you lose the most marks?", .title)
            Txt("Pick all that sound like you.", .body, color: Palette.slate)
            ForEach(Self.markLoss, id: \.id) { m in
                OptionRow(title: m.title, selected: marks.contains(m.id), emoji: m.emoji, multi: true) { toggle(&marks, m.id) }
            }
        case .aim:
            Txt("What's your main aim?", .title)
            Txt("Pick the one that matters most right now.", .body, color: Palette.slate)
            ForEach(Self.aims, id: \.id) { a in
                OptionRow(title: a.title, selected: aim == a.id, emoji: a.emoji) { aim = a.id }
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
        case .code:
            Txt("Have lessons with GCSE2MED?", .title)
            Txt("Enter the code from your tutor to see your timetable, message your tutor and hand in work. No code? Skip this.", .body, color: Palette.slate)
            Field(label: "Class code", text: Binding(get: { code }, set: { code = $0.uppercased() }), placeholder: "G2M-XXXX-XXXX", capitalization: .characters, autocorrect: false)
            if let codeMsg { Banner(tone: codeMsg.ok ? .green : .red, text: codeMsg.text) }
        case .reminders:
            Txt("Get reminders?", .title)
            Txt("A nudge at \(reminder) to keep your streak, a reminder before each lesson, and a message when your tutor replies or marks your work.", .body, color: Palette.slate)
        case .ready:
            readyPage
        }
    }

    /// The panel that opens under a subject once it's picked.
    @ViewBuilder private func subjectDetails(_ s: SubjectID) -> some View {
        if s == .maths {
            Txt("Which paper?", .small, color: Palette.slate)
            Segmented(options: [("foundation", "Foundation"), ("higher", "Higher")], selection: $mathsTier)
        } else if s.hasCards, s == firstScience {
            Txt("Which course?", .small, color: Palette.slate)
            Segmented(options: [("combined", "Combined"), ("triple", "Separate")], selection: $route)
            Txt("Which paper?", .small, color: Palette.slate)
            Segmented(options: [("F", "Foundation"), ("H", "Higher")], selection: $sciTier)
            if subjects.filter(\.hasCards).count > 1 {
                Txt("Applies to all your sciences.", .caption, color: Palette.slate)
            }
        }
        Txt("How does it feel right now?", .small, color: Palette.slate)
        FeelScale(value: Binding(get: { feel[s] }, set: { feel[s] = $0 }), subject: s.name)
    }

    @ViewBuilder private var readyPage: some View {
        Txt("You're set up.", .display)
        Txt("Here's your plan. You can change any of it in Settings.", .body, color: Palette.slate)

        if let examDate {
            let days = Dates.daysUntil(examDate)
            CardBox(tone: .ink, spacing: Space.xxs) {
                Txt("\(days)", .display, color: Palette.highlight)
                Txt(days == 1 ? "day until your first exam" : "days until your first exam", .bodyStrong, color: Palette.white)
                Txt("At \(goal) minutes a day, that's about \(hoursBefore(days)) hours of revision before it.", .small, color: Palette.onInkMuted)
            }
        }

        CardBox {
            Txt("Your plan", .heading)
            ForEach(subjects) { s in PlanRow(icon: s.symbol, tint: Palette.subject(s), title: s.name, detail: subjectSummary(s)) }
            Rule()
            PlanRow(icon: "clock", tint: Palette.blue, title: "\(goal) minutes a day", detail: "Reminder at \(reminder)")
            if let a = Self.aims.first(where: { $0.id == aim }) {
                PlanRow(icon: "flag", tint: Palette.blue, title: "Your aim", detail: a.title)
            }
        }

        if let first = startSubject {
            CardBox(tone: .soft) {
                Txt("We'll start with \(first.name)", .bodyStrong)
                Txt("It's the subject you said feels hardest, so Today puts it first.", .small, color: Palette.slate)
            }
        }

        CardBox {
            Txt("Each day on Today", .heading)
            PlanRow(icon: "rectangle.on.rectangle", tint: Palette.blue, title: "A few flashcards", detail: "From your board's specification")
            PlanRow(icon: "checkmark.circle", tint: Palette.green, title: "A few exam questions", detail: "Marked as soon as you answer")
            PlanRow(icon: "arrow.counterclockwise", tint: Palette.red, title: "Your mistakes", detail: "They come back until you get them right")
        }

        CardBox(tone: .highlight) {
            Txt("We never predict grades.", .bodyStrong)
            Txt("We show what you've actually got right, topic by topic, so you know exactly what to fix next.")
        }
    }

    @ViewBuilder private var footer: some View {
        switch step {
        case .year: AppButton("Continue", disabled: year == nil, action: next)
        case .subjects: AppButton("Continue", disabled: subjects.isEmpty, action: next)
        case .aim: AppButton("Continue", disabled: aim == nil, action: next)
        case .routine:
            AppButton("Continue", loading: busy) {
                Task { if await saveBasics() { next() } }
            }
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

    // MARK: Helpers

    /// The science panel (course and paper) shows under the first science picked.
    private var firstScience: SubjectID? { Self.subjects.map(\.0).first { subjects.contains($0) && $0.hasCards } }

    /// The subject that feels hardest, if they rated any and one stands out.
    private var startSubject: SubjectID? {
        let rated = subjects.filter { $0.hasQuestions || $0.hasCards }.compactMap { s in feel[s].map { (s, $0) } }
        guard let lowest = rated.map(\.1).min(), lowest <= 3 else { return nil }
        return rated.first { $0.1 == lowest }?.0
    }

    private func subjectSummary(_ s: SubjectID) -> String {
        var parts: [String] = []
        if s == .maths { parts.append(mathsTier == "foundation" ? "Foundation" : "Higher") }
        if s.hasCards { parts.append("\(route == "triple" ? "Separate" : "Combined"), \(sciTier == "F" ? "Foundation" : "Higher")") }
        if s == .english { parts.append("Lessons") }
        if let f = feel[s] { parts.append("feels \(FeelScale.labels[f - 1].lowercased())") }
        return parts.joined(separator: ", ")
    }

    private func hoursBefore(_ days: Int) -> Int { max(1, Int((Double(days * goal) / 60).rounded())) }

    private func toggleSubject(_ s: SubjectID) {
        withAnimation(.easeOut(duration: 0.2)) { toggle(&subjects, s) }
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

    // MARK: Actions

    private func saveBasics() async -> Bool {
        busy = true
        var onboarding = auth.profile?.onboarding ?? [:]
        onboarding["scienceTier"] = .string(sciTier)
        onboarding["feel"] = .object(Dictionary(uniqueKeysWithValues: feel.filter { subjects.contains($0.key) }.map { ($0.key.rawValue, JSONValue.number(Double($0.value))) }))
        onboarding["markLoss"] = .from(marks)
        onboarding["aim"] = .from(aim)
        onboarding["startSubject"] = .from(startSubject?.rawValue)
        onboarding["checkSubject"] = nil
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

// MARK: - Onboarding pieces

/// A subject row that opens into its options once picked.
private struct SubjectCard<Details: View>: View {
    let subject: SubjectID
    let emoji: String
    let selected: Bool
    let onToggle: () -> Void
    @ViewBuilder var details: () -> Details

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: Space.sm) {
                    Txt(emoji, .heading).frame(width: 30)
                    Txt(subject.name, .bodyStrong).frame(maxWidth: .infinity, alignment: .leading)
                    Tick(on: selected, square: true)
                }
                .padding(Space.md)
                .frame(minHeight: 64)
            }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(selected ? .isSelected : [])

            if selected {
                VStack(alignment: .leading, spacing: Space.xs) { details() }
                    .padding([.horizontal, .bottom], Space.md)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(selected ? Palette.blueSoft : Palette.card, in: shape)
        .overlay(shape.strokeBorder(selected ? Palette.blue : Palette.mist, lineWidth: 1.5))
        .clipShape(shape)
    }
}

/// Two or three equal-width choices, big enough to tap easily.
private struct Segmented: View {
    let options: [(id: String, label: String)]
    @Binding var selection: String

    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(options, id: \.id) { option in
                let on = selection == option.id
                let shape = RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    selection = option.id
                } label: {
                    Txt(option.label, .bodyStrong, color: on ? Palette.white : Palette.ink, align: .center, lines: 1)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(on ? Palette.ink : Palette.card, in: shape)
                        .overlay(shape.strokeBorder(on ? Palette.ink : Palette.mistStrong, lineWidth: 1.5))
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// A five-step scale from very hard to very easy. The bar fills up to the
/// chosen step, and the chosen word shows underneath.
private struct FeelScale: View {
    @Binding var value: Int?
    let subject: String

    static let labels = ["Very hard", "Hard", "OK", "Easy", "Very easy"]
    private static let colors = [Palette.red, Palette.flame, Palette.amber, Palette.green, Palette.green]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { level in
                    let filled = (value ?? 0) >= level
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        value = level
                    } label: {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(filled ? Self.colors[(value ?? 1) - 1] : Palette.card)
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(filled ? .clear : Palette.mistStrong, lineWidth: 1.5))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("\(subject): \(Self.labels[level - 1])")
                    .accessibilityAddTraits(value == level ? .isSelected : [])
                }
            }
            HStack {
                Txt("Very hard", .caption, color: Palette.slate)
                Spacer()
                if let value { Txt(Self.labels[value - 1], .bodyStrong, color: Self.colors[value - 1]) }
                Spacer()
                Txt("Very easy", .caption, color: Palette.slate)
            }
        }
    }
}

/// One line of the plan on the last page.
private struct PlanRow: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: icon)
                .font(TextStyle.bodyStrong.font)
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Txt(title, .bodyStrong)
                if !detail.isEmpty { Txt(detail, .small, color: Palette.slate) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
