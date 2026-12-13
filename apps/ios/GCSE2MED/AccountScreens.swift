import SwiftUI

// MARK: - Mistake bank

/// Questions whose latest answer was wrong. Sure-but-wrong ones first.
struct MistakesView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    struct Wrong: Decodable, Identifiable {
        var questionId: String
        var subject: String
        var topic: String
        var correct: Bool
        var confident: Bool?
        var mistakeType: String?
        var answeredAt: String
        var id: String { questionId }
    }

    @State private var list: [Wrong]?
    @State private var error: String?

    var body: some View {
        let groups = SubjectID.questionSubjects.compactMap { s -> (SubjectID, [Wrong])? in
            let items = (list ?? []).filter { $0.subject == s.rawValue }
            return items.isEmpty ? nil : (s, items)
        }
        Screen(onRefresh: load) {
            Header(title: "Mistake bank")
            Txt("Every question you got wrong stays here until you get it right. Ones you were sure about come first.", .body, color: Palette.slate)
            if let error { Banner(tone: .red, text: error) }
            if list?.isEmpty == true {
                EmptyState(icon: "checkmark.circle", title: "Nothing to fix", message: "Wrong answers from your practice land here, ready to try again.")
            }
            ForEach(groups, id: \.0) { subject, items in
                CardBox(spacing: 0) {
                    HStack {
                        Txt(subject.name, .heading)
                        Spacer()
                        Tag(label: "\(items.count) to fix", tone: .red)
                    }
                    .padding(.bottom, Space.xs)
                    ForEach(Array(items.prefix(6).enumerated()), id: \.element.id) { i, w in
                        if i > 0 { Rule() }
                        RowView(
                            title: ContentStore.shared.question(id: w.questionId)?.question ?? w.topic,
                            subtitle: [w.topic, w.mistakeType.flatMap(MistakeType.init(rawValue:))?.name, w.confident == true ? "You were sure" : nil, Dates.relativeDay(w.answeredAt)].compactMap { $0 }.joined(separator: " · ")
                        )
                    }
                    RowView(icon: "arrow.clockwise", title: "Fix \(min(items.count, 10)) now", tint: Palette.blue) {
                        router.open(.questions(subject, ids: items.prefix(10).map(\.questionId)))
                    }
                }
            }
        }
        .task { await load() }
        .onChange(of: router.fullScreen) { _, now in if now == nil { Task { try? await Task.sleep(for: .seconds(1)); await load() } } }
    }

    private func load() async {
        guard let uid = auth.userID else { return }
        await ContentStore.shared.prepare()
        do {
            let rows: [Wrong] = try await API.shared.from("question_attempts")
                .select("question_id,subject,topic,correct,confident,mistake_type,answered_at")
                .eq("user_id", uid).order("answered_at", ascending: false).limit(500).fetch()
            var latest: [String: Wrong] = [:]
            var order: [String] = []
            for r in rows where latest[r.questionId] == nil {
                latest[r.questionId] = r
                order.append(r.questionId)
            }
            let wrong = order.compactMap { latest[$0] }.filter { !$0.correct && $0.subject != "english" }
            // Stable sort: sure-but-wrong first, otherwise newest first.
            list = wrong.enumerated().sorted { a, b in
                let (sa, sb) = (a.element.confident == true, b.element.confident == true)
                return sa != sb ? sa : a.offset < b.offset
            }.map(\.element)
            error = nil
        } catch {
            if list == nil { self.error = "Couldn't load your mistakes. Pull down to try again." }
        }
    }
}

// MARK: - Leaderboard

struct LeaderboardView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    struct Entry: Decodable { var rank: Flex; var username: String; var value: Flex; var isMe: Bool }

    private static let metrics: [(id: String, label: String, unit: String)] = [
        ("questions", "Questions", "answered"),
        ("cards", "Flashcards", "reviewed"),
        ("growth", "Topics", "topics practised"),
    ]

    @State private var metric = "questions"
    @State private var rows: [Entry]?

    var body: some View {
        let unit = Self.metrics.first { $0.id == metric }?.unit ?? ""
        Screen {
            Header(title: "This week")
            Txt("Resets every Monday. Based on effort, not grades.", .body, color: Palette.slate)
            if auth.profile?.username == nil {
                Banner(tone: .amber, text: "Pick a username in Settings to appear here.")
            } else if auth.profile?.leaderboardOptOut == true {
                Banner(text: "You've hidden yourself from leaderboards. Change it in Settings.")
            }
            HStack(spacing: Space.xs) {
                ForEach(Self.metrics, id: \.id) { m in Chip(label: m.label, selected: m.id == metric) { metric = m.id } }
            }
            if let rows, rows.isEmpty {
                EmptyState(icon: "trophy", title: "Nobody yet this week", message: "Practise now and you'll be first.", action: "Practise") { router.go(.practise) }
            } else {
                CardBox(spacing: 0) {
                    ForEach(Array((rows ?? []).enumerated()), id: \.offset) { i, r in
                        if i > 0 { Rule() }
                        HStack(spacing: Space.sm) {
                            Txt("\(r.rank.int)", .heading, align: .center).frame(width: 32)
                            Txt(r.username + (r.isMe ? " (you)" : ""), r.isMe ? .bodyStrong : .body).frame(maxWidth: .infinity, alignment: .leading)
                            Txt("\(r.value.int)", .bodyStrong)
                            Txt(unit, .caption, color: Palette.slate)
                        }
                        .padding(.vertical, Space.sm)
                        .padding(.horizontal, Space.sm)
                        .background(r.isMe ? Palette.highlight : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.horizontal, -Space.sm)
                    }
                }
            }
        }
        .task(id: metric) {
            rows = (try? await API.shared.rpc("leaderboard_week", ["p_metric": .string(metric), "p_limit": 30], as: [Entry].self)) ?? rows ?? []
        }
    }
}

// MARK: - Class code

struct RedeemResult: Decodable {
    var ok: Bool
    var error: String?
    var className: String?
    var kind: String?
    var already: Bool?
}

struct JoinView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var busy = false
    @State private var msg: (ok: Bool, text: String)?

    var body: some View {
        Screen {
            Header(title: "Class code")
            VStack(alignment: .leading, spacing: Space.xs) {
                Txt("Join your class", .title)
                Txt("Your tutor gives you a code when you start lessons with GCSE2MED. It links this account to your class, so you see lesson times, chat with your tutor and hand in work here.", .body, color: Palette.slate)
            }
            Field(label: "Code", text: Binding(get: { code }, set: { code = $0.uppercased() }), placeholder: "G2M-XXXX-XXXX", capitalization: .characters, autocorrect: false, onSubmit: redeem)
            if let msg { Banner(tone: msg.ok ? .green : .red, text: msg.text) }
        } footer: {
            if msg?.ok == true {
                AppButton("Go to Lessons") { dismiss(); router.go(.lessons) }
            } else {
                AppButton("Join", loading: busy, action: redeem)
            }
        }
    }

    private func redeem() {
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 6 else { return msg = (false, "Type the whole code, like G2M-AB12-CD34.") }
        busy = true
        Task {
            let res = try? await API.shared.rpc("redeem_join_code", ["p_code": .string(trimmed)], as: RedeemResult.self)
            busy = false
            guard let res, res.ok else { return msg = (false, res?.error ?? "That code didn't work. Check it with your tutor.") }
            await auth.refresh()
            msg = (true, res.kind == "tutor_invite" ? "You're set up as a tutor." : res.already == true ? "You're already in \(res.className ?? "this class")." : "You've joined \(res.className ?? "your class"). Your lessons, messages and work are in the Lessons tab.")
        }
    }
}

// MARK: - Notifications

struct NotificationsView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var rows: [NotificationRow]?

    private static let icons: [String: String] = [
        "lesson_scheduled": "calendar", "lesson_changed": "arrow.left.arrow.right", "lesson_cancelled": "xmark.circle",
        "lesson_reminder": "alarm", "message": "bubble.left", "announcement": "megaphone", "assignment_set": "doc.text",
        "student_joined": "person.badge.plus", "joined_class": "graduationcap", "work_marked": "rosette", "work_submitted": "checkmark.icloud",
    ]

    var body: some View {
        let unread = (rows ?? []).contains { $0.readAt == nil }
        Screen(onRefresh: load) {
            Header(title: "Notifications") {
                if unread { AppButton("Mark all read", tone: .ghost, compact: true, action: readAll) }
            }
            if rows?.isEmpty == true {
                EmptyState(icon: "bell", title: "Nothing yet", message: "Lesson times, messages and marks from your tutor show up here.")
            }
            if let rows, !rows.isEmpty {
                CardBox(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, n in
                        if i > 0 { Rule() }
                        Button { open(n) } label: {
                            HStack(alignment: .top, spacing: Space.sm) {
                                Image(systemName: Self.icons[n.kind] ?? "bell")
                                    .font(.system(size: 18))
                                    .foregroundStyle(n.readAt == nil ? Palette.blue : Palette.slate)
                                    .frame(width: 40, height: 40)
                                    .background(n.readAt == nil ? Palette.blueSoft : Palette.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Txt(n.title, n.readAt == nil ? .bodyStrong : .body)
                                    if let body = n.body { Txt(body, .small, color: Palette.slate, lines: 2) }
                                    Txt(Dates.fromNow(n.createdAt), .caption, color: Palette.slate)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                if n.readAt == nil { Circle().fill(Palette.blue).frame(width: 10, height: 10).padding(.top, 6) }
                            }
                            .padding(.vertical, Space.sm)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let uid = auth.userID else { return }
        rows = (try? await API.shared.from("notifications").select("*").eq("user_id", uid).order("created_at", ascending: false).limit(60).fetch()) ?? rows ?? []
    }

    private func open(_ n: NotificationRow) {
        if n.readAt == nil {
            if let i = rows?.firstIndex(where: { $0.id == n.id }) { rows?[i].readAt = Dates.iso() }
            Task {
                try? await API.shared.from("notifications").eq("id", n.id).update(["read_at": .string(Dates.iso())])
                await auth.refresh()
            }
        }
        if router.hasDestination(n.data) { router.open(notification: n.data) }
    }

    private func readAll() {
        guard let uid = auth.userID else { return }
        let now = Dates.iso()
        rows = rows?.map { var r = $0; r.readAt = r.readAt ?? now; return r }
        Task {
            try? await API.shared.from("notifications").eq("user_id", uid).isNull("read_at").update(["read_at": .string(now)])
            await auth.refresh()
        }
    }
}

// MARK: - Plans

struct PlansView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var plan = "year"
    @State private var note = false

    private static let features = [
        "Unlimited flashcards and exam-style questions",
        "Your weak-spot map for every subject",
        "Mistake bank that brings back what you got wrong",
        "Daily plan built around your weakest topics",
    ]

    var body: some View {
        Screen {
            Header(title: "Plans")
            if auth.fullAccess {
                Banner(tone: .green, text: auth.tuition?.tutored == true ? "You have everything included with your GCSE2MED lessons." : "You have full access.")
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Txt("Practise without limits", .title)
                Txt("Free accounts get \(Usage.freeCards) flashcards and \(Usage.freeQuestions) questions a day.", .body, color: Palette.slate)
            }
            CardBox {
                ForEach(Self.features, id: \.self) { f in
                    HStack(spacing: Space.sm) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Palette.green)
                        Txt(f).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if !auth.fullAccess {
                VStack(spacing: Space.xs) {
                    PlanOption(title: "Year", price: "£20", detail: "About 38p a week", tag: "Best value", selected: plan == "year") { plan = "year" }
                    PlanOption(title: "Month", price: "£6", detail: "Billed monthly", selected: plan == "month") { plan = "month" }
                }
            }
            if note { Banner(tone: .amber, text: "Subscriptions open when the app launches in the App Store. Until then you keep the free daily practice.") }
            CardBox(tone: .soft, onPress: { Browser.open(AppConfig.site("/book")) }) {
                Txt("Want a tutor too?", .bodyStrong)
                Txt("Students in GCSE2MED small-group lessons get the full app included. Tap to book a free taster.", .small, color: Palette.slate)
            }
        } footer: {
            if auth.fullAccess {
                AppButton("Done") { dismiss() }
            } else {
                // In-app purchase goes here once the App Store products exist (see README).
                AppButton(plan == "year" ? "Get a year for £20" : "Get a month for £6") { note = true }
                Txt("Cancel any time in your App Store settings.", .caption, color: Palette.slate, align: .center).frame(maxWidth: .infinity)
            }
        }
    }
}

private struct PlanOption: View {
    let title: String
    let price: String
    let detail: String
    var tag: String? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                ZStack {
                    Circle().strokeBorder(selected ? Palette.blue : Palette.mistStrong, lineWidth: 2)
                    if selected { Circle().fill(Palette.blue).frame(width: 12, height: 12) }
                }
                .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.xs) {
                        Txt(title, .heading)
                        if let tag { Tag(label: tag, tone: .highlight) }
                    }
                    Txt(detail, .small, color: Palette.slate)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Txt(price, .title)
            }
            .padding(Space.md)
            .background(selected ? Palette.blueSoft : Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(selected ? Palette.blue : Palette.mist, lineWidth: 2))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AuthStore.self) private var auth
    @State private var name = ""
    @State private var username = ""
    @State private var msg: (tone: BannerTone, text: String)?
    @State private var pushOn = false
    @State private var deleting = false
    @State private var confirmText = ""
    @State private var askDelete = false

    private static let times = ["16:00", "17:00", "18:00", "19:00", "20:00"]

    var body: some View {
        let p = auth.profile
        let subjects = p?.subjectIDs ?? []
        Screen {
            Header(title: "Settings")
            if let msg { Banner(tone: msg.tone, text: msg.text) }

            SectionTitle(title: "You")
            CardBox {
                Field(label: "Name", text: $name, capitalization: .words, contentType: .name)
                Field(label: "Username", text: $username, hint: "Shown on leaderboards instead of your name.", capitalization: .never, autocorrect: false)
                AppButton("Save", tone: .secondary, compact: true, action: saveNames)
            }

            SectionTitle(title: "Your GCSEs")
            CardBox {
                Txt("Subjects", .bodyStrong)
                Flow {
                    ForEach(SubjectID.allCases) { s in
                        Chip(label: s.name, selected: subjects.contains(s)) {
                            let next = subjects.contains(s) ? subjects.filter { $0 != s } : subjects + [s]
                            save(["subjects": .from(next.map(\.rawValue))])
                        }
                    }
                }
                Rule()
                Txt("Exam board", .bodyStrong)
                Flow {
                    ForEach(Board.allCases, id: \.self) { b in
                        Chip(label: b.name, selected: p?.examBoard == b.rawValue) { save(["exam_board": .string(b.rawValue)]) }
                    }
                }
                Rule()
                Txt("Science", .bodyStrong)
                Flow {
                    Chip(label: "Combined", selected: p?.scienceRoute == "combined") { save(["science_route": "combined"]) }
                    Chip(label: "Triple", selected: p?.scienceRoute == "triple") { save(["science_route": "triple"]) }
                }
                Txt("Maths paper", .bodyStrong)
                Flow {
                    Chip(label: "Foundation", selected: p?.mathsTier == "foundation") { save(["maths_tier": "foundation"]) }
                    Chip(label: "Higher", selected: p?.mathsTier == "higher") { save(["maths_tier": "higher"]) }
                }
            }

            SectionTitle(title: "Reminders")
            CardBox {
                Toggle(isOn: Binding(get: { pushOn }, set: { on in on ? turnOnPush() : (msg = (.green, "To turn notifications off, use your phone's Settings.")) })) {
                    VStack(alignment: .leading, spacing: 0) {
                        Txt("Notifications on this phone", .bodyStrong)
                        Txt("Lesson times, messages from your tutor, marks.", .small, color: Palette.slate)
                    }
                }
                .tint(Palette.blue)
                Rule()
                Txt("Daily practice reminder", .bodyStrong)
                Flow {
                    Chip(label: "Off", selected: p?.reminderTime == nil) { setReminder(nil) }
                    ForEach(Self.times, id: \.self) { t in
                        Chip(label: t, selected: p?.reminderTime?.prefix(5) == Substring(t)) { setReminder(t) }
                    }
                }
            }

            SectionTitle(title: "Privacy")
            CardBox {
                Toggle(isOn: Binding(get: { p?.leaderboardOptOut != true }, set: { save(["leaderboard_opt_out": .bool(!$0)]) })) {
                    VStack(alignment: .leading, spacing: 0) {
                        Txt("Show me on leaderboards", .bodyStrong)
                        Txt("Only your username is shown, never your name.", .small, color: Palette.slate)
                    }
                }
                .tint(Palette.blue)
            }

            SectionTitle(title: "Delete account")
            CardBox {
                Txt("This deletes your account, progress, messages and any work you've handed in, in the app and on the website. If you pay for the app, cancel the subscription in your App Store settings too.")
                Field(label: "Type DELETE to confirm", text: $confirmText, capitalization: .characters, autocorrect: false)
                AppButton("Delete my account", tone: .danger, loading: deleting, disabled: confirmText.trimmingCharacters(in: .whitespaces) != "DELETE") { askDelete = true }
            }
        }
        .onAppear {
            name = p?.fullName ?? ""
            username = p?.username ?? ""
        }
        .task { pushOn = await Push.status() == .authorized }
        .alert("Delete your account?", isPresented: $askDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive, action: deleteAccount)
        } message: {
            Text("This removes your account, progress, messages and handed-in work on the app and the website. It can't be undone.")
        }
    }

    private func save(_ patch: Row, done: String = "Saved.") {
        Task {
            let err = await auth.updateProfile(patch)
            msg = err.map { (.red, $0) } ?? (.green, done)
        }
    }

    private func saveNames() {
        let u = username.trimmingCharacters(in: .whitespaces).lowercased()
        if !u.isEmpty && u.range(of: "^[a-z0-9._]{3,20}$", options: .regularExpression) == nil {
            msg = (.red, "Usernames are 3 to 20 lowercase letters, numbers, dots or underscores.")
            return
        }
        let n = name.trimmingCharacters(in: .whitespaces)
        save(["full_name": n.isEmpty ? .null : .string(n), "username": u.isEmpty ? .null : .string(u)])
    }

    private func setReminder(_ time: String?) {
        save(["reminder_time": .from(time)])
        Task { await Push.scheduleDailyReminder(at: time) }
    }

    private func turnOnPush() {
        Task {
            let r = await Push.register(ask: true)
            pushOn = await Push.status() == .authorized
            if r == .denied { msg = (.red, "Notifications are off for GCSE2MED. Turn them on in your phone's Settings.") }
            if r == .ok {
                msg = (.green, "Notifications are on for this phone.")
                await Push.scheduleDailyReminder(at: auth.profile?.reminderTime.map { String($0.prefix(5)) })
            }
        }
    }

    private func deleteAccount() {
        deleting = true
        Task {
            do {
                try await API.shared.invoke("delete-account", body: ["confirm": "DELETE"])
                deleting = false
                await auth.signOut()
            } catch {
                deleting = false
                msg = (.red, "Couldn't delete your account. Try again, or email us and we'll do it.")
            }
        }
    }
}

// MARK: - Lesson

struct LessonDetailView: View {
    let lessonID: String
    @Environment(Router.self) private var router
    @State private var lesson: Lesson?
    @State private var work: [Assignment] = []
    @State private var loaded = false

    var body: some View {
        if !loaded {
            LoadingView().task { await load() }
        } else if let l = lesson {
            let url = l.meetingUrl ?? l.classes?.meetingUrl
            let past = (Dates.parse(l.endsAt) ?? .distantFuture) < Date()
            Screen {
                Header(title: "Lesson")
                VStack(alignment: .leading, spacing: Space.xs) {
                    Txt(Dates.formatLongDay(l.startsAt), .title)
                    Txt("\(Dates.formatTime(l.startsAt)) to \(Dates.formatTime(l.endsAt))" + (!past && !l.cancelled ? ", \(Dates.fromNow(l.startsAt))" : ""))
                    HStack(spacing: Space.xs) {
                        Tag(label: l.classes?.name ?? "Lesson", tone: .blue)
                        if l.cancelled { Tag(label: "Cancelled", tone: .red) } else if past { Tag(label: "Finished") }
                    }
                }
                if l.cancelled { Banner(tone: .red, text: "This lesson is cancelled. Your tutor will message you about a new time.") }
                if l.title != nil || l.topic != nil || l.notes != nil {
                    CardBox {
                        if let t = l.title { Txt(t, .heading) }
                        if let t = l.topic { Txt("Topic: \(t)") }
                        if let n = l.notes { Txt(n, color: Palette.slate) }
                    }
                }
                if let url, !l.cancelled, !past {
                    AppButton("Join on Teams", icon: "video") { Browser.openMeeting(url) }
                }
                if !l.cancelled && !past {
                    AppButton("Add to calendar", tone: .secondary, icon: "calendar") { Browser.open(AppConfig.site("/account/lessons/\(l.id)/calendar")) }
                }
                if !work.isEmpty {
                    CardBox(spacing: 0) {
                        Txt("Work for this lesson", .heading).padding(.bottom, Space.xs)
                        ForEach(Array(work.enumerated()), id: \.element.id) { i, w in
                            if i > 0 { Rule() }
                            RowView(icon: "doc.text", title: w.title) { router.open(.work(w.id)) }
                        }
                    }
                }
            }
        } else {
            Screen {
                Header(title: "Lesson")
                Banner(tone: .red, text: "This lesson isn't available.")
            }
        }
    }

    private func load() async {
        let api = API.shared
        lesson = try? await api.from("lessons").select("*, classes(name, meeting_url)").eq("id", lessonID).first()
        if lesson != nil {
            work = (try? await api.from("assignments").select("id,class_id,title,due_at,kind").eq("lesson_id", lessonID).eq("archived", false).fetch()) ?? []
        }
        loaded = true
    }
}
