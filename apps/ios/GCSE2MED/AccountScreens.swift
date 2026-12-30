import SwiftUI

// MARK: - Mistake bank

/// Questions whose latest answer was wrong, grouped by topic. They stay
/// until they're answered correctly.
struct MistakesView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    struct Wrong: Decodable {
        var questionId: String
        var subject: String
        var topic: String
        var correct: Bool
    }

    @State private var groups: [RevisitGroup]?
    @State private var error: String?

    var body: some View {
        Screen(onRefresh: load) {
            Header(title: "Mistake bank")
            if let error { Banner(tone: .red, text: error) }
            if groups?.isEmpty == true {
                EmptyState(icon: "checkmark.circle", title: "Nothing to fix")
            }
            ForEach(SubjectID.questionSubjects) { s in
                let mine = (groups ?? []).filter { $0.subject == s }
                if !mine.isEmpty { subjectCard(s, mine) }
            }
        }
        .task { await load() }
        .onChange(of: router.fullScreen) { _, now in if now == nil { Task { try? await Task.sleep(for: .seconds(1)); await load() } } }
    }

    private func subjectCard(_ s: SubjectID, _ mine: [RevisitGroup]) -> some View {
        let ids = Array(mine.flatMap(\.questionIDs).prefix(10))
        return CardBox(spacing: 0) {
            HStack(spacing: Space.sm) {
                BrandIcon(subject: s, size: 40)
                Txt(s.name, .heading).frame(maxWidth: .infinity, alignment: .leading)
                AppButton("Fix \(ids.count)", compact: true) { router.open(.questions(s, ids: ids)) }
            }
            .padding(.bottom, Space.xs)
            ForEach(mine) { g in
                Rule()
                RowView(title: g.topic, onPress: { router.open(.questions(s, ids: Array(g.questionIDs.prefix(10)))) }) { CountBadge(count: g.questionIDs.count) }
            }
        }
    }

    private func load() async {
        guard let uid = auth.userID else { return }
        do {
            let rows: [Wrong] = try await API.shared.from("question_attempts")
                .select("question_id,subject,topic,correct,answered_at")
                .eq("user_id", uid).order("answered_at", ascending: false).limit(500).fetch()
            var seen = Set<String>()
            var out: [RevisitGroup] = []
            for r in rows where !seen.contains(r.questionId) {
                seen.insert(r.questionId)
                guard !r.correct, let subject = SubjectID(rawValue: r.subject), subject.hasQuestions else { continue }
                if let i = out.firstIndex(where: { $0.subject == subject && $0.topic == r.topic }) {
                    out[i].questionIDs.append(r.questionId)
                } else {
                    out.append(RevisitGroup(subject: subject, topic: r.topic, questionIDs: [r.questionId]))
                }
            }
            groups = out
            error = nil
        } catch {
            if groups == nil { self.error = "Couldn't load your mistakes. Pull down to try again." }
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
            Field(label: "The code from your tutor", text: Binding(get: { code }, set: { code = $0.uppercased() }), placeholder: "G2M-XXXX-XXXX", capitalization: .characters, autocorrect: false, onSubmit: redeem)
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
                EmptyState(icon: "bell", title: "Nothing yet", message: nil)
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
        "Unlimited flashcards",
        "Unlimited exam questions",
    ]

    var body: some View {
        Screen {
            Header(title: "Plans")
            if auth.fullAccess {
                Banner(tone: .green, text: auth.tuition?.tutored == true ? "You have everything included with your GCSE2MED lessons." : "You have full access.")
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Txt("Practise without limits", .title)
                Txt("Free gives you \(Usage.freeCards) flashcards and \(Usage.freeQuestions) questions a day.", .body, color: Palette.slate)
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
                    PlanOption(title: "Year", price: "£25", detail: "About 48p a week", tag: "Best value", selected: plan == "year") { plan = "year" }
                    PlanOption(title: "Month", price: "£7", detail: "Billed monthly", selected: plan == "month") { plan = "month" }
                }
            }
            if note { Banner(tone: .amber, text: "Subscriptions open when the app launches in the App Store. Until then you keep the free daily practice.") }
            CardBox(tone: .soft, onPress: { Browser.open(AppConfig.site("/book")) }) {
                Txt("Free with GCSE2MED lessons", .bodyStrong)
                Txt("Book a free taster", .small, color: Palette.blue)
            }
        } footer: {
            if auth.fullAccess {
                AppButton("Done") { dismiss() }
            } else {
                // In-app purchase goes here once the App Store products exist (see README).
                AppButton(plan == "year" ? "Get a year for £25" : "Get a month for £7") { note = true }
                AppButton("Stay on free", tone: .ghost) { dismiss() }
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
    @Environment(Router.self) private var router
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
                Field(label: "Username", text: $username, capitalization: .never, autocorrect: false)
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
                Txt("Exam boards", .bodyStrong)
                ForEach(subjects.isEmpty ? [SubjectID.maths] : subjects) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        Txt(s.name, .small, color: Palette.slate)
                        Segmented(options: Board.allCases.map { ($0.rawValue, $0.name) },
                                  selection: Binding(get: { (p?.board(for: s) ?? .aqa).rawValue }, set: { setBoard($0, for: s) }))
                    }
                }
                Rule()
                Txt("Science course", .bodyStrong)
                Flow {
                    Chip(label: "Combined", selected: p?.scienceRoute == "combined") { save(["science_route": "combined"]) }
                    Chip(label: "Separate", selected: p?.scienceRoute == "triple") { save(["science_route": "triple"]) }
                }
                Txt("Science paper", .bodyStrong)
                Flow {
                    Chip(label: "Foundation", selected: p?.scienceHigher == false) { setScienceTier("F") }
                    Chip(label: "Higher", selected: p?.scienceHigher != false) { setScienceTier("H") }
                }
                Txt("Maths paper", .bodyStrong)
                Flow {
                    Chip(label: "Foundation", selected: p?.mathsTier == "foundation") { save(["maths_tier": "foundation"]) }
                    Chip(label: "Higher", selected: p?.mathsTier == "higher") { save(["maths_tier": "higher"]) }
                }
            }

            SectionTitle(title: "Next exam")
            CardBox(spacing: 0) {
                RowView(glyph: .target, title: p?.examTarget.title ?? "Set a date", subtitle: p?.firstExam.map { Dates.formatLongDay(Dates.iso($0)) }) { router.open(.examDate) }
            }

            SectionTitle(title: "Reminders")
            CardBox {
                Toggle(isOn: Binding(get: { pushOn }, set: { on in on ? turnOnPush() : (msg = (.green, "To turn notifications off, use your phone's Settings.")) })) {
                    VStack(alignment: .leading, spacing: 0) {
                        Txt("Notifications on this phone", .bodyStrong)
                    }
                }
                .tint(Palette.blue)
                Rule()
                Txt("Practice reminder", .bodyStrong)
                if p?.reminderTime != nil {
                    Segmented(options: [("daily", "Every day"), ("weekly", "Once a week")],
                              selection: Binding(get: { p?.weeklyReminder == true ? "weekly" : "daily" }, set: setRepeat), track: Palette.tile)
                }
                Flow {
                    Chip(label: "Off", selected: p?.reminderTime == nil) { setReminder(nil) }
                    ForEach(Self.times, id: \.self) { t in
                        Chip(label: t, selected: p?.reminderTime?.prefix(5) == Substring(t)) { setReminder(t) }
                    }
                }
            }

            SectionTitle(title: "Delete account")
            CardBox {
                Txt("Deletes everything, here and on the website. If you pay for the app, cancel it in your App Store settings too.")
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

    /// Each subject keeps its own board (in the onboarding answers); the
    /// profile's main board follows the first science, for the website.
    private func setBoard(_ raw: String, for subject: SubjectID) {
        var onboarding = auth.profile?.onboarding ?? [:]
        var boards = onboarding["boards"]?.objectValue ?? [:]
        boards[subject.rawValue] = .string(raw)
        onboarding["boards"] = .object(boards)
        var patch: Row = ["onboarding": .object(onboarding)]
        let first = auth.profile?.subjectIDs.first(where: \.hasCards) ?? auth.profile?.subjectIDs.first
        if first == nil || first == subject { patch["exam_board"] = .string(raw) }
        save(patch)
    }

    private func setScienceTier(_ tier: String) {
        var onboarding = auth.profile?.onboarding ?? [:]
        onboarding["scienceTier"] = .string(tier)
        save(["onboarding": .object(onboarding)])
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
        saveReminder(["reminder_time": .from(time)])
    }

    /// Weekly reminders come on the day picked in onboarding (Sunday if none was).
    private func setRepeat(_ how: String) {
        var onboarding = auth.profile?.onboarding ?? [:]
        onboarding["reminderRepeat"] = .string(how)
        saveReminder(["onboarding": .object(onboarding)])
    }

    private func saveReminder(_ patch: Row) {
        Task {
            let err = await auth.updateProfile(patch)
            msg = err.map { (.red, $0) } ?? (.green, "Saved.")
            await Push.scheduleReminder(for: auth.profile)
        }
    }

    private func turnOnPush() {
        Task {
            let r = await Push.register(ask: true)
            pushOn = await Push.status() == .authorized
            if r == .denied { msg = (.red, "Notifications are off for GCSE2MED. Turn them on in your phone's Settings.") }
            if r == .ok {
                msg = (.green, "Notifications are on for this phone.")
                await Push.scheduleReminder(for: auth.profile)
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
