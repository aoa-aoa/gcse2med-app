import SwiftUI

/// The student's Today: days to go, today's plan, and what to go back over.
struct StudentToday: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var plan: TodayPlan?
    @State private var error: String?

    var body: some View {
        Screen(onRefresh: { await load(); await auth.refresh() }) {
            header
            ExamCountdown(exam: auth.profile?.firstExam, target: auth.profile?.examTarget ?? .gcse) { router.open(.examDate) }
            if let error { Banner(tone: .red, text: error) }
            if let next = auth.tuition?.nextLesson { NextLessonCard(lesson: next) }
            planSection
            if let revisit = plan?.revisit, !revisit.isEmpty { revisitSection(revisit) }
        }
        .task { await load() }
        .onChange(of: router.fullScreen) { _, now in
            // Coming back from a round: update the plan and streak.
            if now == nil { Task { try? await Task.sleep(for: .seconds(1)); await load() } }
        }
    }

    private var header: some View {
        let streak = plan?.streak ?? Streak.current
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Txt(Dates.greeting(), .small, color: Palette.slate)
                Txt(auth.profile?.firstName ?? "", .title, lines: 1)
            }
            Spacer()
            HStack(spacing: 6) {
                GlyphShape(glyph: .flame).frame(width: 22, height: 22)
                Txt("\(streak)", .heading)
            }
            .padding(.horizontal, Space.md)
            .frame(height: 44)
            .background(Palette.highlightSoft, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(streak) day streak")
        }
    }

    // MARK: Plan

    private var planSection: some View {
        let items = plan?.items ?? []
        let done = items.filter(\.done).count
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline) {
                Txt("Today's plan", .heading)
                Spacer()
                if !items.isEmpty { Txt("\(done) of \(items.count)", .small, color: Palette.slate) }
            }
            .padding(.top, Space.xs)
            if plan == nil && error == nil {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, Space.xl)
            }
            if plan != nil && items.isEmpty {
                EmptyState(icon: "plus", title: "Add maths or a science", action: "Settings") { router.open(.settings) }
            }
            ForEach(items) { item in
                PlanRow(item: item) { router.open(item.route, plan: item.id) }
            }
        }
    }

    // MARK: Revisit

    private func revisitSection(_ groups: [RevisitGroup]) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionTitle(title: "To revisit", action: groups.count > 4 ? "See all" : nil) { router.open(.mistakes) }
            CardBox(spacing: 0) {
                ForEach(Array(groups.prefix(4).enumerated()), id: \.element.id) { i, g in
                    if i > 0 { Rule() }
                    RowView(subject: g.subject, title: g.topic, onPress: { router.open(.questions(g.subject, ids: Array(g.questionIDs.prefix(10)))) }) {
                        CountBadge(count: g.questionIDs.count)
                    }
                }
            }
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
}

/// One thing to do today: a coloured track down the side, the subject's
/// icon, what it is, and a tick once it's done.
private struct PlanRow: View {
    let item: PlanItem
    let action: () -> Void

    var body: some View {
        let color = item.subject.map(Palette.subject) ?? Palette.blue
        Button(action: action) {
            HStack(spacing: Space.sm) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(color)
                    .frame(width: 6, height: 44)
                BrandIcon(glyph: item.glyph, size: 44, tint: color, fill: color.opacity(0.12))
                VStack(alignment: .leading, spacing: 0) {
                    Txt(item.title, .bodyStrong, color: item.done ? Palette.slate : Palette.ink, lines: 2)
                    Txt(item.detail, .small, color: Palette.slate, lines: 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    Circle().fill(item.done ? Palette.green : color)
                    Image(systemName: item.done ? "checkmark" : "play.fill")
                        .font(.system(size: item.done ? 14 : 12, weight: .bold))
                        .foregroundStyle(Palette.white)
                }
                .frame(width: 34, height: 34)
            }
            .padding(Space.sm)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .cardShadow()
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(item.title), \(item.detail)\(item.done ? ", done" : "")")
    }
}

/// How many questions are waiting, in a small red circle.
struct CountBadge: View {
    let count: Int
    var body: some View {
        Text(verbatim: "\(count)")
            .font(TextStyle.small.font.weight(.bold))
            .foregroundStyle(Palette.red)
            .frame(minWidth: 30, minHeight: 30)
            .background(Palette.redSoft, in: Circle())
            .accessibilityLabel("\(count) \(count == 1 ? "question" : "questions")")
    }
}

/// Days to go, and nothing else.
struct ExamCountdown: View {
    let exam: Date?
    let target: ExamTarget
    let onTap: () -> Void

    private var days: Int? {
        guard let exam else { return nil }
        let cal = Calendar.current
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: exam)).day ?? 0
        return n < 0 ? nil : n
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: Space.md) {
                if let days {
                    Text(verbatim: "\(days)")
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Palette.highlight)
                    VStack(alignment: .leading, spacing: 0) {
                        Txt(days == 1 ? "day" : "days", .heading, color: Palette.white)
                        Txt(target.countdown, .small, color: Palette.white.opacity(0.8))
                    }
                } else {
                    Txt("Set your next exam date", .heading, color: Palette.white)
                }
                Spacer(minLength: 0)
                Image(systemName: "calendar").font(.system(size: 20, weight: .semibold)).foregroundStyle(Palette.white.opacity(0.7))
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .background(Palette.blue, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(days.map { "\($0) days \(target.countdown)" } ?? "Set your next exam date")
        .accessibilityHint("Changes the date")
        .accessibilityAddTraits(.isButton)
    }
}

/// Change what the countdown counts to.
struct ExamDateView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var target: ExamTarget = .mock
    @State private var date = Date()
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Screen(background: Palette.white) {
            Header(title: "Next exam")
            if let error { Banner(tone: .red, text: error) }
            ExamPicker(target: $target, date: $date)
        } footer: {
            AppButton("Save", loading: busy, action: save)
        }
        .onAppear {
            target = auth.profile?.examTarget ?? .gcse
            date = max(auth.profile?.firstExam ?? Date(), Date())
        }
    }

    private func save() {
        busy = true
        Task {
            var onboarding = auth.profile?.onboarding ?? [:]
            onboarding["examTarget"] = .string(target.rawValue)
            error = await auth.updateProfile(["first_exam_date": .string(ExamPicker.dateOnly(date)), "onboarding": .object(onboarding)])
            busy = false
            if error == nil { dismiss() }
        }
    }
}

/// "What are you working towards?" and its date. Used in onboarding too.
struct ExamPicker: View {
    @Binding var target: ExamTarget
    @Binding var date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(ExamTarget.allCases, id: \.self) { t in
                OptionRow(title: t.title, selected: target == t, icon: t.glyph) { target = t }
            }
            DatePicker("Date", selection: $date, in: Date()...Date().addingTimeInterval(4 * 365 * 86_400), displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .background(Palette.tile, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                .padding(.top, Space.xs)
        }
    }

    static func dateOnly(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
}
