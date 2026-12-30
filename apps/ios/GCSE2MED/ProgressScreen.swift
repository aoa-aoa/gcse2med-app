import SwiftUI

/// Progress: this week, each subject, and the marks from a tutor. The spec
/// path lives one tap in, for looking at how much of the spec is covered.
struct ProgressScreen: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    struct MarkRow: Decodable {
        struct A: Decodable { var title: String; var maxMark: Flex? }
        var mark: Flex?
        var assignments: A?
    }

    @State private var week = Array(repeating: 0, count: 7)
    @State private var marks: [MarkRow] = []
    @State private var progress: [SubjectID: Double] = [:]
    @State private var papers = PaperStore.shared

    private static let days = ["M", "T", "W", "T", "F", "S", "S"]

    private var subjects: [SubjectID] {
        let mine = (auth.profile?.subjectIDs ?? []).filter { $0 != .english }
        return mine.isEmpty ? [.maths, .biology, .chemistry, .physics] : mine
    }

    var body: some View {
        Screen(onRefresh: { await load(); await loadSubjects() }) {
            Txt("Progress", .title)
            HStack(spacing: Space.sm) {
                stat(glyph: .flame, value: "\(Streak.current)", label: "day streak", tint: Palette.highlightSoft)
                stat(glyph: .clock, value: "\(Int(Minutes.today.rounded()))/\(auth.profile?.dailyGoalMinutes ?? 20)", label: "min today", tint: Palette.blueSoft)
            }
            weekCard
            SectionTitle(title: "Your spec")
            CardBox(spacing: 0) {
                ForEach(Array(subjects.enumerated()), id: \.element) { i, s in
                    if i > 0 { Rule() }
                    subjectRow(s)
                }
            }
            SectionTitle(title: "Past papers")
            CardBox(spacing: 0) {
                RowView(glyph: .papers, title: "Past paper tracker", onPress: { router.open(.papers) }) {
                    HStack(spacing: Space.xs) {
                        Txt(papers.papers.isEmpty ? "Log your first" : "\(papers.papers.count) logged", .small, color: Palette.slate)
                        Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.slate)
                    }
                }
                ForEach(papers.summaries) { p in
                    Rule()
                    RowView(subject: SubjectID.named(p.subject), title: p.id, onPress: { router.open(.papers) }) { ScorePill(percent: p.average) }
                }
            }
            if !marks.isEmpty { marksCard }
        }
        .task { await load() }
        .task { await loadSubjects() }
        .onChange(of: router.fullScreen) { _, now in
            if now == nil { Task { try? await Task.sleep(for: .seconds(1)); await load(); await loadSubjects() } }
        }
    }

    private func stat(glyph: BrandGlyph, value: String, label: String, tint: Color) -> some View {
        HStack(spacing: Space.sm) {
            BrandIcon(glyph: glyph, size: 44, fill: tint)
            VStack(alignment: .leading, spacing: 0) {
                Txt(value, .heading, lines: 1)
                Txt(label, .small, color: Palette.slate, lines: 1)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .cardShadow()
    }

    private var weekCard: some View {
        let maxDay = max(1, week.max() ?? 1)
        let today = (Calendar.current.component(.weekday, from: Date()) + 5) % 7
        return CardBox(spacing: Space.md) {
            HStack(alignment: .firstTextBaseline) {
                Txt("This week", .heading)
                Spacer()
                Txt("\(week.reduce(0, +)) done", .small, color: Palette.slate)
            }
            HStack(alignment: .bottom, spacing: Space.xs) {
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(week[i] > 0 ? (i == today ? Palette.blue : Palette.sky) : Palette.tile)
                            .frame(height: max(8, Double(week[i]) / Double(maxDay) * 80))
                        Txt(Self.days[i], .caption, color: i == today ? Palette.ink : Palette.slate)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 104, alignment: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Practice per day this week")
        }
    }

    private func subjectRow(_ s: SubjectID) -> some View {
        let value = progress[s] ?? 0
        return Button { router.open(.specPath(s)) } label: {
            HStack(spacing: Space.sm) {
                BrandIcon(subject: s, size: 40)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Txt(s.name, .bodyStrong)
                        Spacer()
                        Txt(progress[s] == nil ? "" : "\(Int((value * 100).rounded()))%", .small, color: Palette.slate)
                    }
                    ProgressBar(value: value, color: Palette.subject(s))
                }
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.slate)
            }
            .frame(minHeight: 68)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(s.name), \(Int((value * 100).rounded())) percent secure")
    }

    private var marksCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle(title: "Marks from your tutor")
            CardBox(spacing: 0) {
                ForEach(Array(marks.enumerated()), id: \.offset) { i, m in
                    if i > 0 { Rule() }
                    HStack(spacing: Space.sm) {
                        Txt(m.assignments?.title ?? "", lines: 1).frame(maxWidth: .infinity, alignment: .leading)
                        Txt(Dates.formatMark(m.mark, m.assignments?.maxMark) ?? "Marked", .bodyStrong)
                    }
                    .frame(minHeight: 48)
                }
            }
        }
    }

    private func loadSubjects() async {
        for s in subjects {
            let topics = await SpecPathData.build(subject: s, profile: auth.profile, userID: auth.userID)
            let nodes = topics.flatMap(\.nodes)
            guard !nodes.isEmpty else { continue }
            progress[s] = nodes.map { min(1, $0.progress) }.reduce(0, +) / Double(nodes.count)
        }
    }

    private func load() async {
        guard let uid = auth.userID else { return }
        await papers.open(uid)
        struct Act: Decodable { var occurredAt: String; var count: Flex? }
        let api = API.shared
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let monday = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? calendar.startOfDay(for: Date())
        async let a: [Act] = (try? api.from("activity_events").select("occurred_at,count").eq("user_id", uid).gte("occurred_at", Dates.iso(monday)).fetch()) ?? []
        async let m: [MarkRow] = auth.tuition?.tutored == true
            ? ((try? api.from("submissions").select("mark, marked_at, assignments(title,max_mark)").eq("student_id", uid).eq("status", "marked").order("marked_at", ascending: false).limit(8).fetch()) ?? [])
            : []
        var w = Array(repeating: 0, count: 7)
        for act in await a {
            guard let d = Dates.parse(act.occurredAt) else { continue }
            w[(Calendar.current.component(.weekday, from: d) + 5) % 7] += act.count?.int ?? 1
        }
        week = w
        marks = await m
    }
}
