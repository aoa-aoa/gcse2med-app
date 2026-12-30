import SwiftUI

/// First-run setup: one question per page, a thin progress bar, big titles,
/// soft tiles, one button.
///
/// Year → subjects (each with its own exam board, course, paper and how it
/// feels) → where marks go → aim → what they're working towards and when →
/// daily goal → reminder → class code → notifications → a short "building
/// your plan" moment → the plan.
///
/// Every answer changes something: where marks go picks the practice (see
/// StudyFocus), the aim and how subjects feel pick whose turn it is (see
/// Planner). Nothing here asks for, shows or implies a grade.
struct OnboardingView: View {
    @Environment(AuthStore.self) private var auth

    private enum Step: Int, CaseIterable { case year, subjects, marks, aim, examDate, goal, reminder, code, notifications, building, plan }

    private static let subjects: [SubjectID] = [.maths, .biology, .chemistry, .physics, .english]
    private static let aims: [(id: String, glyph: BrandGlyph, title: String)] = [
        ("catch_up", .catchUp, "Catch up on topics I've missed"),
        ("mocks", .mocks, "Get ready for my mocks"),
        ("top_marks", .topMarks, "Push for the top marks"),
        ("consistent", .everyDay, "Revise a bit every day"),
    ]

    private enum Remind { case daily, weekly, off }
    private static let weekdays = [(2, "Mon"), (3, "Tue"), (4, "Wed"), (5, "Thu"), (6, "Fri"), (7, "Sat"), (1, "Sun")]

    @State private var step: Step = .year
    @State private var forward = true
    @State private var year: Int?
    @State private var subjects: [SubjectID] = []
    @State private var boards: [SubjectID: Board] = [:]
    @State private var mathsTier = "higher"
    @State private var route = "combined"
    @State private var sciTier = "H"
    /// How each subject feels, 0 (very hard) to 1 (very easy).
    @State private var feel: [SubjectID: Double] = [:]
    @State private var marks: [StudyFocus] = []
    /// How many cards or questions we have for each of those.
    @State private var found: [StudyFocus: Int] = [:]
    @State private var aim: String?
    @State private var target: ExamTarget = .gcse
    @State private var examDate = OnboardingView.defaultExam(year: 11)
    @State private var goal = 20
    @State private var customGoal = ""
    @State private var customOn = false
    @State private var reminder = OnboardingView.time(17, 30)
    @State private var remind: Remind = .daily
    @State private var weekday = 1
    @State private var code = ""
    @State private var codeMsg: (ok: Bool, text: String)?
    @State private var busy = false
    @State private var error: String?
    @State private var started = false
    @State private var totalItems: Int?
    @FocusState private var customFocus: Bool

    var body: some View {
        Group {
            switch step {
            case .building:
                BuildingPlanView(steps: buildingSteps) { go(.plan) }
                    .task { await saveBasics() }
            case .plan:
                planPage
            default:
                questionPage
            }
        }
        .onAppear {
            guard !started, let p = auth.profile else { return }
            started = true
            year = p.yearGroup
            subjects = p.subjectIDs
        }
    }

    // MARK: Question pages

    private var questionPage: some View {
        Screen(background: Palette.white) {
            HStack(spacing: Space.md) {
                BackButton(action: back)
                ProgressBar(value: Double(step.rawValue + 1) / Double(Step.plan.rawValue), color: Palette.blue, track: Palette.tile, height: 6)
            }
            .padding(.bottom, Space.sm)
            if let error { Banner(tone: .red, text: error) }
            VStack(alignment: .leading, spacing: Space.md) { content }
                .id(step)
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
        } footer: {
            footer
        }
    }

    private func title(_ text: String, _ sub: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Txt(text, .title)
            if let sub { Txt(sub, .body, color: Palette.slate) }
        }
        .padding(.bottom, Space.sm)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .year:
            title("Which year are you in?")
            ForEach([9, 10, 11], id: \.self) { y in OptionRow(title: "Year \(y)", selected: year == y) { pickYear(y) } }
            OptionRow(title: "Resitting or Year 12", selected: year == 12) { pickYear(12) }
        case .subjects:
            title("Which subjects?")
            ForEach(Self.subjects, id: \.self) { s in
                SubjectSetup(subject: s, selected: subjects.contains(s), onToggle: { toggleSubject(s) }) { subjectDetails(s) }
            }
        case .marks:
            title("Where do you lose marks?", "Pick all that apply.")
            ForEach(StudyFocus.allCases) { m in
                OptionRow(title: m.title, selected: marks.contains(m), icon: m.glyph, multi: true) { toggle(&marks, m) }
            }
        case .aim:
            title("What's your main aim?")
            ForEach(Self.aims, id: \.id) { a in
                OptionRow(title: a.title, selected: aim == a.id, icon: a.glyph) { pickAim(a.id) }
            }
        case .examDate:
            title("What are you working towards?")
            ExamPicker(target: Binding(get: { target }, set: { pickTarget($0) }), date: $examDate)
            let days = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: examDate)).day ?? 0)
            Txt("\(days) days to go", .heading, color: Palette.blue, align: .center).frame(maxWidth: .infinity)
        case .goal:
            title("How long can you revise each day?")
            ForEach([10, 20, 30, 45], id: \.self) { m in
                OptionRow(title: "\(m) minutes", selected: !customOn && goal == m) {
                    customOn = false
                    customFocus = false
                    goal = m
                }
            }
            OptionRow(title: customOn ? "Custom: \(goal) minutes" : "Custom", selected: customOn) {
                customOn = true
                customFocus = true
            }
            if customOn {
                HStack(spacing: Space.sm) {
                    TextField("Minutes", text: $customGoal)
                        .keyboardType(.numberPad)
                        .focused($customFocus)
                        .font(.system(size: 28, weight: .bold))
                        .multilineTextAlignment(.center)
                        .frame(width: 120)
                        .modifier(InputStyle())
                        .onChange(of: customGoal) { _, v in
                            let digits = v.filter(\.isNumber)
                            if digits != v { customGoal = digits }
                            if let n = Int(digits) { goal = min(180, max(5, n)) }
                        }
                    Txt("minutes (5 to 180)", .body, color: Palette.slate)
                }
            }
        case .reminder:
            title("When should we remind you?")
            OptionRow(title: "Every day", selected: remind == .daily, icon: .everyDay) { remind = .daily }
            OptionRow(title: "Once a week", selected: remind == .weekly, icon: .bell) { remind = .weekly }
            OptionRow(title: "No reminders", selected: remind == .off, icon: .bellOff) { remind = .off }
            if remind == .weekly {
                HStack(spacing: 4) {
                    ForEach(Self.weekdays, id: \.0) { day in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            weekday = day.0
                        } label: {
                            Text(verbatim: day.1)
                                .font(TextStyle.small.font.weight(.semibold))
                                .foregroundStyle(weekday == day.0 ? Palette.white : Palette.ink)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(weekday == day.0 ? Palette.blue : Palette.tile, in: Capsule())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
            if remind != .off {
                DatePicker("Reminder time", selection: $reminder, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .background(Palette.tile, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            }
        case .code:
            title("Have lessons with us?", "Add the class code from your tutor.")
            Field(label: "Class code", text: Binding(get: { code }, set: { code = $0.uppercased() }), placeholder: "G2M-XXXX-XXXX", capitalization: .characters, autocorrect: false)
            if let codeMsg { Banner(tone: codeMsg.ok ? .green : .red, text: codeMsg.text) }
        case .notifications:
            title("Turn on notifications?")
            VStack(spacing: Space.sm) {
                if remind != .off { NotificationPreview(title: "Time for a quick round", text: "Today's plan is ready.") }
                if codeMsg?.ok == true { NotificationPreview(title: "Lesson tomorrow at 17:00", text: "Moles and concentration") }
            }
            .padding(.vertical, Space.md)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var footer: some View {
        switch step {
        case .year: AppButton("Continue", disabled: year == nil, action: next)
        case .subjects: AppButton("Continue", disabled: subjects.isEmpty, action: next)
        case .marks: AppButton("Continue", disabled: marks.isEmpty, action: next)
        case .aim: AppButton("Continue", disabled: aim == nil, action: next)
        case .code:
            if codeMsg?.ok == true {
                AppButton("Continue", action: next)
            } else {
                let has = !code.trimmingCharacters(in: .whitespaces).isEmpty
                AppButton(has ? "Join my class" : "Skip", tone: has ? .primary : .secondary, loading: busy, action: redeem)
                if has { AppButton("Skip", tone: .ghost, action: next) }
            }
        case .notifications:
            AppButton("Turn on", icon: "bell") {
                Task {
                    if await Push.register(ask: true) == .ok {
                        await Push.saveToken()
                        if remind != .off { await Push.scheduleReminder(at: Self.hhmm(reminder), weekday: remind == .weekly ? weekday : nil) }
                    }
                    next()
                }
            }
            AppButton("Not now", tone: .ghost, action: next)
        default: AppButton("Continue", action: next)
        }
    }

    /// Board, course, paper and the feel slider, opened under a picked subject.
    @ViewBuilder private func subjectDetails(_ s: SubjectID) -> some View {
        let sciences = subjects.filter(\.hasCards)
        Txt("Exam board", .small, color: Palette.slate)
        Segmented(options: Board.allCases.map { ($0.rawValue, $0 == .ocr ? "OCR" : $0.name) },
                  selection: Binding(get: { (boards[s] ?? .aqa).rawValue }, set: { boards[s] = Board(rawValue: $0) ?? .aqa }))
        if s == .maths {
            Txt("Which paper?", .small, color: Palette.slate)
            Segmented(options: [("foundation", "Foundation"), ("higher", "Higher")], selection: $mathsTier)
        } else if s.hasCards {
            Txt("Which course?", .small, color: Palette.slate)
            Segmented(options: [("combined", "Combined"), ("triple", "Separate")], selection: $route)
            Txt("Which paper?", .small, color: Palette.slate)
            Segmented(options: [("F", "Foundation"), ("H", "Higher")], selection: $sciTier)
            if sciences.count > 1 {
                Txt("The same for all your sciences.", .caption, color: Palette.slate)
            }
        }
        Txt("How does it feel right now?", .small, color: Palette.slate).padding(.top, Space.xs)
        FeelSlider(value: Binding(get: { feel[s] ?? 0.5 }, set: { feel[s] = $0 }), subject: s.name)
    }

    // MARK: The plan

    /// What the loading screen says: their boards, then what we found for
    /// each thing they told us, so it's clear the answers are being used.
    private var buildingSteps: [String] {
        let names = Set(subjects.map { (boards[$0] ?? .aqa).name }).sorted().joined(separator: " and ")
        let focus = marks.prefix(3).map { m in found[m].map { n in n > 0 ? "\(n) \(m.unit)" : m.fix } ?? m.fix }
        return ["Matching your \(names) spec"] + focus + ["\(goal) minutes a day"]
    }

    private var planPage: some View {
        let promise = planPromise
        return Screen(background: Palette.white) {
            Txt("Your plan is ready", .title).padding(.top, Space.lg)

            VStack(alignment: .leading, spacing: Space.md) {
                VStack(alignment: .leading, spacing: 0) {
                    Txt(promise.lead, .small, color: Palette.white.opacity(0.8))
                    Txt(promise.big, .display, color: Palette.white)
                }
                GoalSlider(minutes: $goal)
                HStack {
                    Txt("\(goal) minutes a day", .bodyStrong, color: Palette.white)
                    Spacer()
                    Txt("Drag to change", .small, color: Palette.white.opacity(0.8))
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.blue, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))

            Txt("Built for you", .heading).padding(.top, Space.xs)
            VStack(alignment: .leading, spacing: 0) {
                if let line = aimLine { PlanLine(glyph: line.glyph, title: line.title, detail: "Your aim") }
                if target != .gcse, aim != "mocks" {
                    Rule()
                    PlanLine(glyph: .mocks, title: "High-yield cards first", detail: target == .mock ? "For your mock" : "For your test")
                }
                ForEach(marks) { m in
                    Rule()
                    PlanLine(glyph: m.glyph, title: (found[m] ?? 0) > 0 ? "\(found[m] ?? 0) \(m.unit)" : m.fix, detail: m.title)
                }
            }
            .padding(.horizontal, Space.md)
            .background(Palette.tile, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

            Txt("Your subjects", .heading).padding(.top, Space.xs)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(subjects.enumerated()), id: \.element) { i, s in
                    if i > 0 { Rule() }
                    PlanLine(glyph: .subject(s), title: s.name, detail: subjectSummary(s))
                }
            }
            .padding(.horizontal, Space.md)
            .background(Palette.tile, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            if let error { Banner(tone: .red, text: error) }
        } footer: {
            AppButton("Start revising", loading: busy, action: finish)
        }
    }

    /// The promise at the top of the plan. GCSEs need the whole spec, so that's a date.
    /// A mock or class test only covers some of it, so that's how much practice fits in first.
    private var planPromise: (lead: String, big: String) {
        if target == .gcse {
            guard let finish = coverageDate(goal: goal) else { return ("Everything covered by", "your exams") }
            return finish <= examDate ? ("Everything covered by", Self.dayMonth(finish)) : ("High-yield topics first, everything by", Self.dayMonth(finish))
        }
        let calendar = Calendar.current
        let days = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: examDate)).day ?? 1)
        let count = min(totalItems ?? .max, Int(perDay(goal)) * days)
        let some = subjects.filter { $0.hasCards || $0.hasQuestions }
        let unit = !some.contains(where: \.hasCards) ? "questions" : some.allSatisfy(\.hasCards) ? "flashcards" : "cards and questions"
        return ("Before your \(target == .mock ? "mock" : "test") on \(Self.dayMonth(examDate))", "\(count >= 100 ? count / 10 * 10 : count) \(unit)")
    }

    /// What their aim changes.
    private var aimLine: (glyph: BrandGlyph, title: String)? {
        switch aim {
        case "catch_up":
            let hardest = subjects.min { (feel[$0] ?? 0.5) < (feel[$1] ?? 0.5) }
            return (.catchUp, "Extra time on \(hardest?.name ?? "your hardest subject")")
        case "mocks": return (.mocks, "High-yield cards first")
        case "top_marks": return (.topMarks, "Harder questions most days")
        case "consistent": return (.everyDay, "A short plan every day")
        default: return nil
        }
    }

    // MARK: Helpers

    private func pickYear(_ y: Int) {
        year = y
        pickTarget(target)
    }

    private func pickAim(_ id: String) {
        aim = id
        if id == "mocks" { pickTarget(.mock) }
    }

    /// Moves the date wheel to a sensible place for what they're working towards.
    private func pickTarget(_ t: ExamTarget) {
        target = t
        switch t {
        case .gcse: examDate = Self.defaultExam(year: year ?? 11)
        case .mock: examDate = Date().addingTimeInterval(42 * 86_400)
        case .test: examDate = Date().addingTimeInterval(14 * 86_400)
        }
    }

    private func subjectSummary(_ s: SubjectID) -> String {
        var parts = [(boards[s] ?? .aqa).name]
        if s == .maths { parts.append(mathsTier == "foundation" ? "Foundation" : "Higher") }
        if s.hasCards {
            parts.append(route == "triple" ? "Separate" : "Combined")
            parts.append(sciTier == "F" ? "Foundation" : "Higher")
        }
        return parts.joined(separator: ", ")
    }

    /// Roughly how many flashcards and questions the student's subjects hold.
    private func countItems() async -> Int {
        let content = ContentStore.shared
        let profile = draftProfile()
        var total = 0
        for s in subjects {
            if s.hasCards {
                total += (try? await content.cards(s, profile: profile).count) ?? 900
            } else if s.hasQuestions {
                total += (try? await content.questions(s, profile: profile).count) ?? 150
            }
        }
        return total
    }

    /// New items a day: about two a minute, with roughly half the time on reviews.
    private func perDay(_ goal: Int) -> Double { max(5, Double(goal)) }

    private func coverageDate(goal: Int) -> Date? {
        guard let total = totalItems, total > 0 else { return nil }
        let days = Int((Double(total) / perDay(goal)).rounded(.up))
        return Calendar.current.date(byAdding: .day, value: days, to: Date())
    }

    /// The profile as it will be once saved, so content can be counted for the right boards and tiers.
    private func draftProfile() -> Profile? {
        guard var p = auth.profile else { return nil }
        p.subjects = subjects.map(\.rawValue)
        p.scienceRoute = route
        p.mathsTier = mathsTier
        p.examBoard = (subjects.first.flatMap { boards[$0] } ?? .aqa).rawValue
        var onboarding = p.onboarding ?? [:]
        onboarding["scienceTier"] = .string(sciTier)
        onboarding["boards"] = .object(Dictionary(uniqueKeysWithValues: subjects.map { ($0.rawValue, JSONValue.string((boards[$0] ?? .aqa).rawValue)) }))
        p.onboarding = onboarding
        return p
    }

    private func toggleSubject(_ s: SubjectID) {
        withAnimation(.easeOut(duration: 0.22)) {
            toggle(&subjects, s)
            if subjects.contains(s), boards[s] == nil { boards[s] = .aqa }
        }
    }

    private func go(_ s: Step) {
        error = nil
        forward = s.rawValue > step.rawValue
        withAnimation(.easeOut(duration: 0.22)) { step = s }
        if s == .goal, totalItems == nil { Task { totalItems = await countItems() } }
    }

    private func next() {
        customFocus = false
        if step == .subjects { totalItems = nil; Task { totalItems = await countItems() } }
        if step == .marks { Task { await findFocusWork() } }
        // Nothing to notify them about: no reminders and no class.
        if step == .code, remind == .off, codeMsg?.ok != true { return go(.building) }
        go(Step(rawValue: min(step.rawValue + 1, Step.plan.rawValue)) ?? .plan)
    }

    private func findFocusWork() async {
        let profile = draftProfile()
        for m in marks { found[m] = await m.count(subjects: subjects, profile: profile) }
    }

    private func back() {
        if step.rawValue > 0 { go(Step(rawValue: step.rawValue - 1)!) } else { Task { await auth.signOut() } }
    }

    private func toggle<T: Equatable>(_ list: inout [T], _ value: T) {
        if let i = list.firstIndex(of: value) { list.remove(at: i) } else { list.append(value) }
    }

    // MARK: Dates

    static func time(_ h: Int, _ m: Int) -> Date {
        Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
    }

    static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 17, c.minute ?? 30)
    }

    static func dayMonth(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "d MMMM"
        return f.string(from: d)
    }

    /// GCSE exams usually start in the second week of May. Year 11 sit them
    /// this coming May, Year 10 the May after, and so on; resits in November.
    static func defaultExam(year: Int) -> Date {
        let cal = Calendar.current
        let now = Date()
        let thisYear = cal.component(.year, from: now)
        let mayThisYear = cal.date(from: DateComponents(year: thisYear, month: 5, day: 11)) ?? now
        let nextMay = mayThisYear > now.addingTimeInterval(30 * 86_400) ? thisYear : thisYear + 1
        let target: Int
        switch year {
        case 12:
            let nov = cal.date(from: DateComponents(year: thisYear, month: 11, day: 2)) ?? now
            return nov > now ? nov : (cal.date(from: DateComponents(year: nextMay, month: 5, day: 11)) ?? now)
        case 10: target = nextMay + 1
        case 9: target = nextMay + 2
        default: target = nextMay
        }
        return cal.date(from: DateComponents(year: target, month: 5, day: 11)) ?? now
    }

    // MARK: Saving

    private func saveBasics() async {
        busy = true
        defer { busy = false }
        var onboarding = auth.profile?.onboarding ?? [:]
        onboarding["scienceTier"] = .string(sciTier)
        onboarding["boards"] = .object(Dictionary(uniqueKeysWithValues: subjects.map { ($0.rawValue, JSONValue.string((boards[$0] ?? .aqa).rawValue)) }))
        onboarding["feel"] = .object(Dictionary(uniqueKeysWithValues: subjects.compactMap { s in feel[s].map { (s.rawValue, JSONValue.number(($0 * 100).rounded())) } }))
        onboarding["markLoss"] = .from(marks.map(\.rawValue))
        onboarding["aim"] = .from(aim)
        onboarding["examTarget"] = .string(target.rawValue)
        onboarding["reminderRepeat"] = .string(remind == .weekly ? "weekly" : "daily")
        onboarding["reminderWeekday"] = .number(Double(weekday))
        let mainBoard = (subjects.first(where: \.hasCards).flatMap { boards[$0] } ?? subjects.first.flatMap { boards[$0] } ?? .aqa).rawValue
        let err = await auth.updateProfile([
            "year_group": .from(year),
            "exam_board": .string(mainBoard),
            "subjects": .from(subjects.map(\.rawValue)),
            "maths_tier": .string(mathsTier),
            "science_route": .string(route),
            "first_exam_date": .string(ExamPicker.dateOnly(examDate)),
            "daily_goal_minutes": .number(Double(goal)),
            "reminder_time": remind != .off ? .string(Self.hhmm(reminder)) : .null,
            "onboarding": .object(onboarding),
        ])
        error = err
        if totalItems == nil { totalItems = await countItems() }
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
            var patch: Row = ["onboarded_at": .string(Dates.iso()), "daily_goal_minutes": .number(Double(goal))]
            if let error, !error.isEmpty {
                // The first save failed (no signal?): try everything again.
                await saveBasics()
                patch["daily_goal_minutes"] = .number(Double(goal))
            }
            // Today opens on the plans page once, for students who aren't in lessons with us.
            UserDefaults.standard.set(true, forKey: "g2m-show-plans")
            let err = await auth.updateProfile(patch)
            await auth.refresh()
            busy = false
            if let err { error = err }
            // Once onboarded_at is set, the app switches to Today by itself.
        }
    }
}

// MARK: - Onboarding pieces

/// A subject tile that opens into its options once picked.
private struct SubjectSetup<Details: View>: View {
    let subject: SubjectID
    let selected: Bool
    let onToggle: () -> Void
    @ViewBuilder var details: () -> Details

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                onToggle()
            } label: {
                HStack(spacing: Space.sm) {
                    BrandIcon(glyph: .subject(subject), size: 40, onBlue: selected)
                    VStack(alignment: .leading, spacing: 0) {
                        Txt(subject.name, .bodyStrong, color: selected ? Palette.white : Palette.ink)
                        if subject == .english { Txt("Lessons only for now", .small, color: selected ? Palette.white.opacity(0.8) : Palette.slate) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: selected ? "chevron.up" : "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(selected ? Palette.white : Palette.blue)
                }
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)
                .frame(minHeight: 64)
                .background(selected ? Palette.blue : Palette.tile)
            }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(selected ? .isSelected : [])

            if selected {
                VStack(alignment: .leading, spacing: Space.xs) { details() }
                    .padding(Space.md)
                    .background(Palette.blueSoft)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .clipShape(shape)
    }
}

/// Two or three equal choices in a pill track (Cal AI's segmented look).
struct Segmented: View {
    let options: [(id: String, label: String)]
    @Binding var selection: String
    var track: Color = Palette.white

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.id) { option in
                let on = selection == option.id
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.easeOut(duration: 0.15)) { selection = option.id }
                } label: {
                    Text(verbatim: option.label)
                        .font(TextStyle.small.font.weight(.semibold))
                        .foregroundStyle(on ? Palette.white : Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(on ? Palette.blue : Color.clear, in: Capsule())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(track, in: Capsule())
    }
}

/// A bar you drag: a little for "very hard", a lot for "very easy".
struct FeelSlider: View {
    @Binding var value: Double
    let subject: String

    static func label(_ v: Double) -> String {
        switch v {
        case ..<0.2: "Very hard"
        case ..<0.4: "Hard"
        case ..<0.6: "Okay"
        case ..<0.8: "Easy"
        default: "Very easy"
        }
    }

    /// One colour for the whole line: light blue at "very hard", darker the easier it feels.
    static func tone(_ feel: Double) -> Color {
        let stops: [(Double, (Double, Double, Double))] = [(0, (168, 197, 255)), (0.5, (92, 136, 255)), (1, (24, 58, 214))]
        let v = min(1, max(0, feel))
        let k = v <= 0.5 ? 0 : 1
        let (a, b) = (stops[k], stops[k + 1])
        let t = (v - a.0) / (b.0 - a.0)
        func mix(_ x: Double, _ y: Double) -> Double { (x + (y - x) * t) / 255 }
        return Color(.sRGB, red: mix(a.1.0, b.1.0), green: mix(a.1.1, b.1.1), blue: mix(a.1.2, b.1.2))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Txt(Self.label(value), .bodyStrong, color: Palette.blue)
            GeometryReader { geo in
                let w = geo.size.width
                let x = CGFloat(value) * (w - 28)
                ZStack(alignment: .leading) {
                    Capsule().fill(Self.tone(value)).frame(height: 14)
                    Circle()
                        .fill(Palette.white)
                        .frame(width: 28, height: 28)
                        .shadow(color: Palette.ink.opacity(0.2), radius: 4, y: 2)
                        .overlay(Circle().strokeBorder(Self.tone(value), lineWidth: 4))
                        .offset(x: x)
                }
                .frame(height: 30)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    let v = Double(min(max(0, (g.location.x - 14) / (w - 28)), 1))
                    if Self.label(v) != Self.label(value) { UISelectionFeedbackGenerator().selectionChanged() }
                    value = v
                })
            }
            .frame(height: 30)
            HStack {
                Txt("Very hard", .caption, color: Palette.slate)
                Spacer()
                Txt("Very easy", .caption, color: Palette.slate)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("How \(subject) feels")
        .accessibilityValue(Self.label(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(1, value + 0.2)
            case .decrement: value = max(0, value - 0.2)
            @unknown default: break
            }
        }
    }
}

/// The daily goal on the plan page: drag for more or fewer minutes.
private struct GoalSlider: View {
    @Binding var minutes: Int

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let frac = min(1, max(0, CGFloat(minutes - 10) / 80))
            let x = frac * (w - 30)
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.white.opacity(0.18)).frame(height: 10)
                Capsule().fill(Palette.white).frame(width: x + 15, height: 10)
                Circle().fill(Palette.white).frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                    .offset(x: x)
            }
            .frame(height: 32)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let f = min(max(0, (g.location.x - 15) / (w - 30)), 1)
                let m = Int((10 + f * 80) / 5) * 5
                if m != minutes {
                    UISelectionFeedbackGenerator().selectionChanged()
                    minutes = max(10, min(90, m))
                }
            })
        }
        .frame(height: 32)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily goal")
        .accessibilityValue("\(minutes) minutes")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: minutes = min(90, minutes + 5)
            case .decrement: minutes = max(10, minutes - 5)
            @unknown default: break
            }
        }
    }
}

private struct PlanLine: View {
    let glyph: BrandGlyph
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: Space.sm) {
            BrandIcon(glyph: glyph, size: 44, fill: Palette.white)
            VStack(alignment: .leading, spacing: 0) {
                Txt(title, .bodyStrong)
                Txt(detail, .small, color: Palette.slate)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Space.sm)
    }
}

/// What a reminder looks like on the lock screen.
private struct NotificationPreview: View {
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Text(verbatim: "2")
                .font(.custom(FontName.display, size: 18))
                .foregroundStyle(Palette.ink)
                .frame(width: 38, height: 38)
                .background(Palette.highlight, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Txt("GCSE2MED", .caption, color: Palette.slate)
                    Spacer()
                    Txt("now", .caption, color: Palette.slate)
                }
                Txt(title, .bodyStrong)
                Txt(text, .small, color: Palette.slate)
            }
        }
        .padding(Space.md)
        .background(Palette.tile, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
}

/// "We're building your plan": a short loading moment with a counting ring
/// and a checklist, while the answers save.
private struct BuildingPlanView: View {
    let steps: [String]
    let onDone: () -> Void
    @State private var progress = 0.0
    @State private var ticked = 0

    var body: some View {
        VStack(spacing: Space.xl) {
            Spacer()
            ZStack {
                Circle().stroke(Palette.tile, lineWidth: 14)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(AngularGradient(colors: [Palette.sky, Palette.blue, Palette.blue], center: .center), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(verbatim: "\(Int(progress * 100))%")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
            }
            .frame(width: 170, height: 170)
            Txt("Building your plan", .title, align: .center)
            VStack(alignment: .leading, spacing: Space.sm) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    HStack(spacing: Space.sm) {
                        ZStack {
                            Circle().fill(i < ticked ? Palette.blue : Palette.tile)
                            if i < ticked { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.white) }
                        }
                        .frame(width: 26, height: 26)
                        Txt(s, .bodyStrong, color: i < ticked ? Palette.ink : Palette.slate)
                    }
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.tile.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            Spacer()
        }
        .padding(.horizontal, Space.lg)
        .frame(maxWidth: maxContentWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.white.ignoresSafeArea())
        .task {
            for i in 1...20 {
                try? await Task.sleep(for: .milliseconds(170))
                withAnimation(.linear(duration: 0.17)) { progress = Double(i) / 20 }
                let now = i * steps.count / 20
                if now != ticked { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { ticked = now } }
            }
            try? await Task.sleep(for: .milliseconds(350))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onDone()
        }
    }
}
