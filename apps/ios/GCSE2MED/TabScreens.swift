import SwiftUI

// MARK: - Next lesson card

struct NextLessonCard: View {
    let lesson: NextLesson
    var label = "Next lesson"

    var body: some View {
        let start = Dates.parse(lesson.startsAt) ?? .distantFuture
        let untilStart = start.timeIntervalSinceNow
        let soon = untilStart < 15 * 60
        let started = untilStart <= 0
        CardBox(tone: .ink, padding: Space.lg) {
            Txt(label, .caption, color: Palette.highlight)
            Txt("\(Dates.relativeDay(lesson.startsAt)), \(Dates.formatTime(lesson.startsAt))", .title, color: Palette.white)
            Txt([lesson.className, lesson.title, lesson.topic].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "), .body, color: Palette.onInkMuted)
            if started { Txt("On now, ends \(Dates.formatTime(lesson.endsAt))", .small, color: Palette.onInkMuted) }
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
                NextLessonCard(lesson: next.asNext, label: "You're teaching next")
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

// MARK: - Lessons

/// Everyone sees this tab. Students in a class get their lessons; everyone
/// else gets a page about joining.
struct LessonsTab: View {
    @Environment(AuthStore.self) private var auth
    var body: some View {
        if auth.hasLessons { LessonsView() } else { JoinLessonsView() }
    }
}

/// What GCSE2MED lessons are, for students who aren't in a class yet.
struct JoinLessonsView: View {
    @Environment(Router.self) private var router

    private static let points: [(icon: String, title: String)] = [
        ("person.3.fill", "Small groups, live online"),
        ("checkmark.seal.fill", "Your work marked by your tutor"),
        ("bubble.left.and.bubble.right.fill", "Message your tutor in the app"),
        ("lock.open.fill", "The full app, free while you're with us"),
    ]

    var body: some View {
        Screen {
            Txt("Lessons", .title)
            VStack(alignment: .leading, spacing: Space.lg) {
                Wordmark(onInk: true, size: 20)
                Txt("Learn it with a tutor", .display, color: Palette.white)
                VStack(alignment: .leading, spacing: Space.md) {
                    ForEach(Self.points, id: \.title) { p in
                        HStack(spacing: Space.sm) {
                            Image(systemName: p.icon)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Palette.blue)
                                .frame(width: 36, height: 36)
                                .background(Palette.white, in: Circle())
                            Txt(p.title, .bodyStrong, color: Palette.white)
                        }
                    }
                }
                HStack(spacing: Space.xs) {
                    ForEach([SubjectID.maths, .biology, .chemistry, .physics], id: \.self) { s in
                        BrandIcon(glyph: .subject(s), size: 44, onBlue: true)
                    }
                }
                AppButton("Book a free taster", tone: .highlight) { Browser.open(AppConfig.site("/book")) }
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.blue, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
            AppButton("I have a class code", tone: .secondary, icon: "key") { router.open(.join) }
        }
    }
}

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
                    Txt("Scheduling, setting work and marking are in the tutor portal.")
                    AppButton("Open tutor portal", tone: .secondary, icon: "arrow.up.right.square", compact: true) { Browser.open(AppConfig.site("/tutor")) }
                }
            } else if let next = auth.tuition?.nextLesson {
                NextLessonCard(lesson: next)
            } else {
                EmptyState(icon: "calendar", title: "No lesson booked yet")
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
                RowView(icon: "gearshape", title: "Settings") { router.open(.settings) }
            }

            CardBox(spacing: 0) {
                RowView(icon: "key", title: "I have a class code") { router.open(.join) }
                if !auth.fullAccess {
                    Rule()
                    RowView(icon: "star", title: "Go unlimited", tint: Palette.blue) { router.open(.plans) }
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
                RowView(icon: "globe", title: "Website") { Browser.open(AppConfig.siteURL) }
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
