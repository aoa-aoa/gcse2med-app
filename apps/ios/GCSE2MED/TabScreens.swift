import SwiftUI

// MARK: - Next lesson card

struct NextLessonCard: View {
    let lesson: NextLesson
    var label = "NEXT LESSON"

    var body: some View {
        let start = Dates.parse(lesson.startsAt) ?? .distantFuture
        let untilStart = start.timeIntervalSinceNow
        let soon = untilStart < 15 * 60
        let started = untilStart <= 0
        CardBox(tone: .ink, padding: Space.lg) {
            Txt(label, .caption, color: Palette.highlight)
            Txt("\(Dates.relativeDay(lesson.startsAt)), \(Dates.formatTime(lesson.startsAt))", .title, color: Palette.white)
            Txt([lesson.className, lesson.title, lesson.topic].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "), .body, color: Palette.onInkMuted)
            Txt("\(started ? "On now" : "Starts \(Dates.fromNow(lesson.startsAt))") · ends \(Dates.formatTime(lesson.endsAt))", .small, color: Palette.onInkMuted)
            if let url = lesson.meetingUrl {
                AppButton(soon ? "Join on Teams now" : "Teams link", tone: soon ? .highlight : .onInk, icon: "video") { Browser.openMeeting(url) }
                    .padding(.top, Space.xs)
            }
        }
    }
}

// MARK: - Today

struct TodayView: View {
    @Environment(AuthStore.self) private var auth
    var body: some View {
        if auth.profile?.isStudent == true { StudentToday() } else { StaffToday() }
    }
}

/// Tutors and admins: what needs them today. Teaching tools live in the web portal.
private struct StaffToday: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    struct Data {
        var lessons: [Lesson]
        var unread: Int
        var firstUnread: ChatThread?
        var toMark: Int
    }

    @State private var data: Data?
    @State private var error: String?

    private func load() async {
        let api = API.shared
        do {
            async let lessons: [Lesson] = api.from("lessons").select("*, classes(name)").eq("status", "scheduled").gte("ends_at", Dates.iso()).order("starts_at").limit(3).fetch()
            async let threads: [ChatThread] = (try? api.rpc("my_threads", as: [ChatThread].self)) ?? []
            async let toMark: Int = (try? api.from("submissions").select("id").eq("status", "submitted").count()) ?? 0
            let direct = await threads.filter { !$0.isAnnouncements }
            data = Data(lessons: try await lessons, unread: direct.reduce(0) { $0 + $1.unread.int }, firstUnread: direct.first { $0.unread.int > 0 }, toMark: await toMark)
            error = nil
        } catch {
            if data == nil { self.error = (error as? APIError)?.isNetwork == true ? "No connection. Pull down to try again." : "Couldn't load. Pull down to try again." }
        }
    }

    var body: some View {
        Screen(onRefresh: { await load(); await auth.refresh() }) {
            VStack(alignment: .leading, spacing: 0) {
                Txt(Dates.greeting(), .small, color: Palette.slate)
                Txt(auth.profile?.firstName ?? "", .title)
            }
            if let error { Banner(tone: .red, text: error) }
            if let next = data?.lessons.first {
                NextLessonCard(lesson: next.asNext, label: "YOU'RE TEACHING NEXT")
            } else if data != nil {
                EmptyState(icon: "calendar", title: "No lessons booked", message: "Schedule lessons in the tutor portal and students are notified straight away.")
            }
            HStack(spacing: Space.sm) {
                CardBox(onPress: {
                    if let t = data?.firstUnread { router.open(.thread(t.id)) } else { router.go(.lessons) }
                }) {
                    Txt("\(data?.unread ?? 0)", .display, color: (data?.unread ?? 0) > 0 ? Palette.blue : Palette.ink)
                    Txt("unread messages from students", .small, color: Palette.slate)
                }
                CardBox(onPress: { Browser.open(AppConfig.site("/tutor")) }) {
                    Txt("\(data?.toMark ?? 0)", .display, color: (data?.toMark ?? 0) > 0 ? Palette.amber : Palette.ink)
                    Txt("pieces of work to mark", .small, color: Palette.slate)
                }
            }
            if let lessons = data?.lessons, lessons.count > 1 {
                SectionTitle(title: "After that")
                CardBox(spacing: 0) {
                    ForEach(lessons.dropFirst()) { l in
                        Button { router.open(.lesson(l.id)) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Txt("\(Dates.relativeDay(l.startsAt)), \(Dates.formatTime(l.startsAt))", .bodyStrong)
                                Txt([l.classes?.name, l.title].compactMap { $0 }.joined(separator: " · "), .small, color: Palette.slate)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, Space.xs)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
            AppButton("Open tutor portal", tone: .secondary, icon: "arrow.up.right.square") { Browser.open(AppConfig.site("/tutor")) }
            Txt("Scheduling, setting work, marking and the gradebook are on the website.", .small, color: Palette.slate, align: .center).frame(maxWidth: .infinity)
        }
        .task { await load() }
    }
}

private struct StudentToday: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var plan: TodayPlan?
    @State private var error: String?

    var body: some View {
        let weak = (plan?.topics ?? []).filter { $0.status == .weak }.sorted { ($0.accuracyPct?.value ?? 0) < ($1.accuracyPct?.value ?? 0) }.prefix(3)
        let done = plan?.items.filter(\.done).count ?? 0
        Screen(onRefresh: { await load(); await auth.refresh() }) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Txt(Dates.greeting(), .small, color: Palette.slate)
                    Txt(auth.profile?.firstName ?? "", .title)
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill").foregroundStyle(Palette.flame)
                    Txt("\(plan?.streak ?? 0)", .bodyStrong)
                }
                .padding(.horizontal, Space.sm)
                .padding(.vertical, 6)
                .background(Palette.card, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.mist, lineWidth: 1))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(plan?.streak ?? 0) day streak")
            }

            if let error { Banner(tone: .red, text: error) }
            if let next = auth.tuition?.nextLesson { NextLessonCard(lesson: next) }

            CardBox {
                HStack {
                    Txt("Today's plan", .heading)
                    Spacer()
                    Txt("\(done) of \(plan?.items.count ?? 0) done", .small, color: Palette.slate)
                }
                ProgressBar(value: plan.map { Double(done) / Double(max(1, $0.items.count)) } ?? 0)
                ForEach(plan?.items ?? []) { item in
                    Button { open(item) } label: {
                        HStack(spacing: Space.sm) {
                            ZStack {
                                Circle().fill(item.done ? Palette.green : Palette.card)
                                if item.done {
                                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.white)
                                } else {
                                    Circle().strokeBorder(Palette.mistStrong, lineWidth: 2)
                                }
                            }
                            .frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 0) {
                                Txt(item.title, .bodyStrong, color: item.done ? Palette.slate : Palette.ink)
                                Txt(item.detail, .small, color: Palette.slate)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.slate)
                        }
                        .padding(.vertical, Space.xs)
                    }
                    .buttonStyle(PressStyle())
                }
            }

            SectionTitle(title: "Your weak spots", action: "Full map") { router.go(.progress) }
            if weak.isEmpty {
                EmptyState(icon: "chart.xyaxis.line", title: "No weak spots yet", message: "Answer some questions and the topics that need work show up here.", action: "Practise now") { router.go(.practise) }
            } else {
                CardBox {
                    ForEach(Array(weak)) { t in
                        Button {
                            if t.attempts.value > 0 || !t.subject.hasCards { router.open(.questions(t.subject, topic: t.topic)) } else { router.open(.flashcards(t.subject, topic: t.topic)) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: Space.sm) {
                                    Txt(ContentStore.shared.topicTitle(subject: t.subject, topic: t.topic), .bodyStrong, lines: 1).frame(maxWidth: .infinity, alignment: .leading)
                                    Tag(label: t.subject.name)
                                }
                                ProgressBar(value: (t.accuracyPct?.value ?? 0) / 100, color: Palette.red)
                                Txt(t.attempts.value > 0 ? "\(t.correct.int) of \(t.attempts.int) right" : "Flashcards to practise", .small, color: Palette.slate)
                            }
                            .padding(.vertical, Space.xs)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }

            if let exam = auth.profile?.firstExamDate {
                CardBox(tone: .soft) {
                    HStack {
                        Txt("First exam in", .bodyStrong)
                        Spacer()
                        Txt("\(Dates.daysUntil(String(exam.prefix(10)))) days", .title)
                    }
                }
            }
        }
        .task { await load() }
        .onChange(of: router.fullScreen) { _, now in
            // Coming back from a practice round: update the plan and streak.
            if now == nil { Task { try? await Task.sleep(for: .seconds(1)); await load() } }
        }
    }

    private func load() async {
        guard let uid = auth.userID else { return }
        await ContentStore.shared.prepare()
        do {
            plan = try await Planner.build(userID: uid, profile: auth.profile)
            error = nil
        } catch {
            if plan == nil { self.error = (error as? APIError)?.isNetwork == true ? "No connection. Pull down to try again." : "Couldn't load today's plan. Pull down to try again." }
        }
    }

    private func open(_ item: PlanItem) {
        switch item.kind {
        case .cards: router.open(.flashcards(item.subject ?? .chemistry, due: true))
        case .questions: router.open(.questions(item.subject ?? .maths, topic: item.topic))
        case .mistakes: router.open(.mistakes)
        }
    }
}

// MARK: - Practise

struct PractiseView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var usage = Usage.today()

    var body: some View {
        let mine: (SubjectID) -> Bool = { s in (auth.profile?.subjectIDs ?? []).isEmpty || auth.profile!.subjectIDs.contains(s) }
        let cardSubjects = SubjectID.cardSubjects.filter(mine)
        let questionSubjects = SubjectID.questionSubjects.filter(mine)
        Screen {
            Txt("Practise", .title)
            Txt("Every answer updates your weak-spot map, here and on the website.", .body, color: Palette.slate)
            if !auth.fullAccess {
                CardBox(tone: .soft, onPress: { router.open(.plans) }) {
                    Txt("Free today: \(max(0, Usage.freeCards - usage.cards)) flashcards and \(max(0, Usage.freeQuestions - usage.questions)) questions left", .bodyStrong)
                    Txt("Students with GCSE2MED lessons get everything. Tap to see plans.", .small, color: Palette.slate)
                }
            }

            SectionTitle(title: "Flashcards")
            CardBox(spacing: 0) {
                ForEach(Array(cardSubjects.enumerated()), id: \.element) { i, s in
                    if i > 0 { Rule() }
                    RowView(icon: s.symbol, title: s.name, subtitle: "Flip, fill the gaps, match up", tint: Palette.subject(s)) { router.open(.flashcards(s)) }
                }
                if cardSubjects.isEmpty {
                    Txt("Flashcards cover the sciences. Add a science in Settings to see them.", .small, color: Palette.slate).padding(.vertical, Space.sm)
                }
            }

            SectionTitle(title: "Exam-style questions")
            CardBox(spacing: 0) {
                ForEach(Array(questionSubjects.enumerated()), id: \.element) { i, s in
                    if i > 0 { Rule() }
                    RowView(icon: s.symbol, title: s.name, subtitle: "Say how sure you are, then check", tint: Palette.subject(s)) { router.open(.questions(s)) }
                }
            }

            SectionTitle(title: "Fix your mistakes")
            CardBox(spacing: 0, onPress: { router.open(.mistakes) }) {
                RowView(icon: "arrow.clockwise", title: "Mistake bank", subtitle: "Every question you got wrong, until you get it right", tint: Palette.red) { Tag(label: "Fix-it", tone: .red) }
            }
        }
        .onAppear { usage = Usage.today() }
        .onChange(of: router.fullScreen) { _, _ in usage = Usage.today() }
    }
}

// MARK: - Lessons

struct LessonsView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    struct Data {
        var lessons: [Lesson]
        var threads: [ChatThread]
        var assignments: [Assignment]
        var subs: [String: Submission]
    }

    @State private var data: Data?
    @State private var error: String?

    var body: some View {
        let staff = auth.isStaff
        let assignments = data?.assignments ?? []
        let todo = assignments.filter { data?.subs[$0.id] == nil }
        let handed = assignments.filter { data?.subs[$0.id]?.status == "submitted" }
        let marked = Array(assignments.filter { data?.subs[$0.id]?.marked == true }.prefix(5))
        let threads = (data?.threads ?? []).filter { staff ? !$0.isAnnouncements : true }
        Screen(onRefresh: { await load(); await auth.refresh() }) {
            Txt(staff ? "Your classes" : "Lessons", .title)
            if let error { Banner(tone: .red, text: error) }
            if staff {
                CardBox(tone: .soft) {
                    Txt("Reply to students here. Scheduling, setting work and the gradebook are in the tutor portal on the website.")
                    AppButton("Open tutor portal", tone: .secondary, icon: "arrow.up.right.square", compact: true) { Browser.open(AppConfig.site("/tutor")) }
                }
            } else if let next = auth.tuition?.nextLesson {
                NextLessonCard(lesson: next)
            } else {
                EmptyState(icon: "calendar", title: "No lesson booked yet", message: "When your tutor adds your next lesson, it shows here and you get a notification.")
            }

            SectionTitle(title: "Messages")
            CardBox(spacing: 0) {
                ForEach(Array(threads.enumerated()), id: \.element.id) { i, t in
                    if i > 0 { Rule() }
                    RowView(
                        icon: t.isAnnouncements ? "megaphone" : "bubble.left.and.bubble.right",
                        title: t.isAnnouncements ? "\(t.className): announcements" : staff ? "\(t.studentName ?? "Student") · \(t.className)" : "\(auth.tuition?.tutorFirstNames(classID: t.classId) ?? "Your tutor") · \(t.className)",
                        subtitle: t.lastMessage ?? (staff ? "No messages yet" : t.isAnnouncements ? "News from your tutor" : "Ask anything, send photos of your work"),
                        tint: t.isAnnouncements ? Palette.amber : Palette.blue,
                        onPress: { router.open(.thread(t.id)) }
                    ) {
                        if t.unread.int > 0 { Tag(label: "\(t.unread.int) new", tone: .red) } else { Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.slate) }
                    }
                }
                if threads.isEmpty { Txt("No conversations yet.", .small, color: Palette.slate).padding(.vertical, Space.sm) }
            }

            if !staff {
                SectionTitle(title: "Work to hand in")
                if todo.isEmpty {
                    Txt("Nothing to hand in right now.", .small, color: Palette.slate)
                } else {
                    CardBox(spacing: 0) {
                        ForEach(Array(todo.enumerated()), id: \.element.id) { i, a in
                            if i > 0 { Rule() }
                            let overdue = (Dates.parse(a.dueAt) ?? .distantFuture) < Date()
                            RowView(icon: "doc.text", title: a.title, subtitle: a.dueAt.map { "Due \(Dates.relativeDay($0)), \(Dates.formatTime($0))" } ?? "No due date", onPress: { router.open(.work(a.id)) }) {
                                Tag(label: overdue ? "Overdue" : "To do", tone: overdue ? .red : .amber)
                            }
                        }
                    }
                }
                if !handed.isEmpty || !marked.isEmpty {
                    SectionTitle(title: "Handed in and marked")
                    CardBox(spacing: 0) {
                        ForEach(Array((handed + marked).enumerated()), id: \.element.id) { i, a in
                            if i > 0 { Rule() }
                            if let s = data?.subs[a.id] {
                                RowView(
                                    icon: s.marked ? "rosette" : "checkmark.icloud",
                                    title: a.title,
                                    subtitle: s.marked ? "Marked. Tap for feedback" : "Handed in \(s.submittedAt.map(Dates.formatDay) ?? "")",
                                    tint: s.marked ? Palette.green : Palette.blue,
                                    onPress: { router.open(.work(a.id)) }
                                ) {
                                    if s.marked { Tag(label: Dates.formatMark(s.mark, a.maxMark) ?? "Marked", tone: .green) } else { Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.slate) }
                                }
                            }
                        }
                    }
                }
            }

            SectionTitle(title: "Coming up")
            CardBox(spacing: 0) {
                ForEach(Array((data?.lessons ?? []).enumerated()), id: \.element.id) { i, l in
                    if i > 0 { Rule() }
                    RowView(
                        icon: l.cancelled ? "xmark.circle" : "calendar",
                        title: "\(Dates.relativeDay(l.startsAt)), \(Dates.formatTime(l.startsAt))",
                        subtitle: [l.classes?.name, l.title, l.cancelled ? "Cancelled" : nil].compactMap { $0 }.joined(separator: " · "),
                        tint: l.cancelled ? Palette.red : Palette.ink,
                        onPress: { router.open(.lesson(l.id)) }
                    )
                }
                if (data?.lessons ?? []).isEmpty { Txt("No lessons booked.", .small, color: Palette.slate).padding(.vertical, Space.sm) }
            }
            if !staff, let classes = auth.tuition?.classes, !classes.isEmpty {
                Txt(classes.map { "\($0.name) (\($0.subject?.name ?? ""))" }.joined(separator: " · "), .small, color: Palette.slate)
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let uid = auth.userID else { return }
        let api = API.shared
        let staff = auth.isStaff
        do {
            async let lessons: [Lesson] = api.from("lessons").select("*, classes(name)").gte("ends_at", Dates.iso()).order("starts_at").limit(12).fetch()
            async let threads: [ChatThread] = (try? api.rpc("my_threads", as: [ChatThread].self)) ?? []
            async let assignments: [Assignment] = staff ? [] : api.from("assignments").select("*").eq("archived", false).order("created_at", ascending: false).limit(30).fetch()
            async let subs: [Submission] = staff ? [] : api.from("submissions").select("*").eq("student_id", uid).fetch()
            data = Data(
                lessons: try await lessons,
                threads: await threads,
                assignments: try await assignments,
                subs: Dictionary(try await subs.map { ($0.assignmentId, $0) }, uniquingKeysWith: { a, _ in a })
            )
            error = nil
        } catch {
            if data == nil { self.error = (error as? APIError)?.isNetwork == true ? "No connection. Pull down to try again." : "Couldn't load your lessons. Pull down to try again." }
        }
    }
}

// MARK: - Progress

struct ProgressScreen: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    struct MarkRow: Decodable {
        struct A: Decodable { var title: String; var maxMark: Flex? }
        var mark: Flex?
        var assignments: A?
    }

    @State private var topics: [TopicStatus] = []
    @State private var week = Array(repeating: 0, count: 7)
    @State private var marks: [MarkRow] = []
    @State private var pick: SubjectID?
    @State private var error: String?

    private static let days = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        let subjects = topics.map(\.subject).reduce(into: [SubjectID]()) { if !$0.contains($1) { $0.append($1) } }
        let subject = pick ?? subjects.first
        let shown = topics.filter { $0.subject == subject }.sorted { $0.status.sortOrder < $1.status.sortOrder }
        let maxDay = max(1, week.max() ?? 1)
        let todayIndex = (Calendar.current.component(.weekday, from: Date()) + 5) % 7
        Screen(onRefresh: load) {
            Txt("Progress", .title)
            if let error { Banner(tone: .red, text: error) }
            CardBox {
                HStack {
                    Txt("This week", .heading)
                    Spacer()
                    Txt("\(week.reduce(0, +)) things practised", .small, color: Palette.slate)
                }
                HStack(alignment: .bottom, spacing: Space.xs) {
                    ForEach(0..<7, id: \.self) { i in
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                .fill(week[i] > 0 ? (i == todayIndex ? Palette.blue : Palette.ink) : Palette.mist)
                                .frame(height: max(6, Double(week[i]) / Double(maxDay) * 72))
                            Txt(Self.days[i], .caption, color: i == todayIndex ? Palette.ink : Palette.slate)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 96, alignment: .bottom)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Practice per day this week")
            }

            SectionTitle(title: "Topic map", action: auth.profile?.username != nil ? "Leaderboard" : nil) { router.open(.leaderboard) }
            Txt("Secure means 3 or more right on at least 2 different days, and 80% or more right overall. Under 50% is a weak spot.", .small, color: Palette.slate)
            if subjects.isEmpty {
                EmptyState(icon: "map", title: "Your topic map starts here", message: "Each topic turns green, amber or red as you practise.", action: "Start practising") { router.go(.practise) }
            } else {
                Flow(spacing: Space.xs) {
                    ForEach(subjects, id: \.self) { s in Chip(label: s.name, selected: s == subject) { pick = s } }
                }
                HStack(spacing: Space.xs) {
                    ForEach([TopicStatus.Status.secure, .gettingThere, .weak], id: \.self) { s in
                        CardBox(padding: Space.sm, spacing: 2, alignment: .center) {
                            Txt("\(shown.filter { $0.status == s }.count)", .title, color: color(s), align: .center)
                            Txt(s.label, .caption, color: Palette.slate, align: .center)
                        }
                    }
                }
                CardBox {
                    ForEach(shown) { t in
                        Button {
                            guard let subject, subject != .english else { return }
                            if t.attempts.value == 0 && subject.hasCards { router.open(.flashcards(subject, topic: t.topic)) } else { router.open(.questions(subject, topic: t.topic)) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: Space.sm) {
                                    Txt(ContentStore.shared.topicTitle(subject: t.subject, topic: t.topic), .bodyStrong, lines: 2).frame(maxWidth: .infinity, alignment: .leading)
                                    Tag(label: t.status.label, tone: tone(t.status))
                                }
                                ProgressBar(value: (t.accuracyPct?.value ?? t.flashcardBestPct?.value ?? 0) / 100, color: color(t.status), height: 6)
                                let parts = [t.attempts.value > 0 ? "\(t.correct.int) of \(t.attempts.int) questions right" : nil, (t.cardsSeen?.value ?? 0) > 0 ? "\(t.cardsSeen!.int) flashcards seen" : nil].compactMap { $0 }
                                if !parts.isEmpty { Txt(parts.joined(separator: " · "), .caption, color: Palette.slate) }
                            }
                            .padding(.vertical, Space.xs)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }

            if !marks.isEmpty {
                SectionTitle(title: "Marks from your tutor")
                CardBox(spacing: 0) {
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, m in
                        HStack(spacing: Space.sm) {
                            Txt(m.assignments?.title ?? "", lines: 1).frame(maxWidth: .infinity, alignment: .leading)
                            Txt(Dates.formatMark(m.mark, m.assignments?.maxMark) ?? "Marked", .bodyStrong)
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
        }
        .task { await load() }
    }

    private func color(_ s: TopicStatus.Status) -> Color {
        switch s {
        case .secure: Palette.green
        case .gettingThere: Palette.amber
        case .weak: Palette.red
        case .notStarted: Palette.mistStrong
        }
    }

    private func tone(_ s: TopicStatus.Status) -> TagTone {
        switch s {
        case .secure: .green
        case .gettingThere: .amber
        case .weak: .red
        case .notStarted: .neutral
        }
    }

    private func load() async {
        guard let uid = auth.userID else { return }
        struct Act: Decodable { var occurredAt: String; var count: Flex? }
        let api = API.shared
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let monday = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? calendar.startOfDay(for: Date())
        do {
            async let t: [TopicStatus] = api.from("topic_status").select("*").eq("user_id", uid).fetch()
            async let a: [Act] = (try? api.from("activity_events").select("occurred_at,count").eq("user_id", uid).gte("occurred_at", Dates.iso(monday)).fetch()) ?? []
            async let m: [MarkRow] = auth.tuition?.tutored == true
                ? ((try? api.from("submissions").select("mark, marked_at, assignments(title,max_mark)").eq("student_id", uid).eq("status", "marked").order("marked_at", ascending: false).limit(8).fetch()) ?? [])
                : []
            await ContentStore.shared.prepare()
            topics = try await t
            var w = Array(repeating: 0, count: 7)
            for act in await a {
                guard let d = Dates.parse(act.occurredAt) else { continue }
                w[(Calendar.current.component(.weekday, from: d) + 5) % 7] += act.count?.int ?? 1
            }
            week = w
            marks = await m
            error = nil
        } catch {
            if topics.isEmpty { self.error = (error as? APIError)?.isNetwork == true ? "No connection. Pull down to try again." : "Couldn't load your progress. Pull down to try again." }
        }
    }
}

// MARK: - Me

struct MeView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var confirmSignOut = false

    var body: some View {
        let p = auth.profile
        Screen {
            HStack(spacing: Space.md) {
                Txt(p?.initials ?? "?", .title)
                    .frame(width: 64, height: 64)
                    .background(Palette.highlight, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Txt(p?.fullName ?? p?.username ?? "", .heading)
                    Txt(auth.email ?? "", .small, color: Palette.slate, lines: 1)
                    Flow(spacing: 6) {
                        if auth.isStaff { Tag(label: p?.role == "admin" ? "Admin" : "Tutor", tone: .blue) }
                        if auth.tuition?.tutored == true { Tag(label: "Tutored student", tone: .highlight) } else if auth.fullAccess { Tag(label: "Full access", tone: .green) } else { Tag(label: "Free") }
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            DevPreviewSection()

            CardBox(spacing: 0) {
                RowView(icon: "bell", title: "Notifications", onPress: { router.open(.notifications) }) {
                    if auth.unreadNotifications > 0 { Tag(label: "\(auth.unreadNotifications) new", tone: .red) } else { Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.slate) }
                }
                Rule()
                RowView(icon: "gearshape", title: "Settings", subtitle: "Subjects, reminders, username, account") { router.open(.settings) }
                Rule()
                RowView(icon: "trophy", title: "Weekly leaderboard") { router.open(.leaderboard) }
                Rule()
                RowView(icon: "arrow.clockwise", title: "Mistake bank") { router.open(.mistakes) }
            }

            CardBox(spacing: 0) {
                RowView(icon: "key", title: "I have a class code", subtitle: "From your GCSE2MED tutor") { router.open(.join) }
                if !auth.fullAccess {
                    Rule()
                    RowView(icon: "star", title: "Plans", subtitle: "Unlimited flashcards and questions", tint: Palette.blue) { router.open(.plans) }
                }
            }

            if let classes = auth.tuition?.classes, !classes.isEmpty {
                CardBox {
                    Txt("Your classes", .heading)
                    ForEach(classes) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Txt(c.name, .bodyStrong)
                            Txt((c.subject?.name ?? "") + (c.tutors.isEmpty ? "" : " · with " + c.tutors.map { $0.name ?? "your tutor" }.joined(separator: ", ")), .small, color: Palette.slate)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            CardBox(spacing: 0) {
                RowView(icon: "globe", title: "Open the website", subtitle: "Same account, same progress") { Browser.open(AppConfig.siteURL) }
                Rule()
                RowView(icon: "checkmark.shield", title: "Privacy") { Browser.open(AppConfig.site("/privacy")) }
                Rule()
                RowView(icon: "rectangle.portrait.and.arrow.right", title: "Log out", tint: Palette.red) { confirmSignOut = true }
            }
        }
        .alert("Log out?", isPresented: $confirmSignOut) {
            Button("Cancel", role: .cancel) {}
            Button("Log out", role: .destructive) { Task { await auth.signOut() } }
        } message: {
            Text("Your progress is saved to your account.")
        }
    }
}
