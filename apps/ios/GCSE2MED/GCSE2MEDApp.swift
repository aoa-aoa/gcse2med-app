import SwiftUI

@main
struct GCSE2MEDApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var auth = AuthStore()
    @State private var router = Router()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(auth)
                .environment(router)
                .tint(Palette.blue)
                .dynamicTypeSize(.xSmall ... .accessibility1)
                .preferredColorScheme(.light)
                .task { await auth.start() }
                .onChange(of: scenePhase) { _, phase in
                    // Send anything studied offline when the app comes back.
                    if phase == .active, auth.signedIn { Task { await Outbox.shared.flush() } }
                }
        }
    }
}

/// Splash, then signed-out pages, onboarding, or the app.
struct RootView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    var body: some View {
        Group {
            if !auth.ready {
                SplashView()
            } else if !auth.signedIn {
                NavigationStack { WelcomeView() }
            } else if auth.profile == nil {
                if let error = auth.loadError {
                    AccountErrorView(message: error)
                } else {
                    SplashView()
                }
            } else if !auth.onboarded {
                OnboardingView()
            } else {
                MainTabView()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: auth.ready)
        .animation(.easeInOut(duration: 0.2), value: auth.signedIn)
        .animation(.easeInOut(duration: 0.2), value: auth.onboarded)
        .onChange(of: auth.signedIn) { _, signedIn in if !signedIn { router.reset() } }
    }
}

/// Matches the launch screen, so there's no flash between the two.
struct SplashView: View {
    var body: some View {
        ZStack {
            Palette.blue.ignoresSafeArea()
            Image("SplashIcon").resizable().scaledToFit().frame(width: 220)
        }
    }
}

struct AccountErrorView: View {
    @Environment(AuthStore.self) private var auth
    let message: String
    @State private var busy = false

    var body: some View {
        Screen {
            Wordmark().padding(.top, Space.md)
            Txt("Couldn't open your account", .title).padding(.top, Space.xl)
            Banner(tone: .red, text: message)
        } footer: {
            AppButton("Try again", loading: busy) {
                busy = true
                Task { await auth.refresh(); busy = false }
            }
            AppButton("Log out", tone: .ghost) { Task { await auth.signOut() } }
        }
    }
}

struct MainTabView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @State private var taps = NotificationTaps.shared

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            tab(.today, "Today", "sun.max") { TodayView() }
            tab(.practise, "Practise", "bolt") { PractiseView() }
            tab(.lessons, "Lessons", "person.2", badge: (auth.tuition?.unreadMessages.int ?? 0) + (auth.tuition?.workDue.int ?? 0)) { LessonsTab() }
            tab(.progress, "Progress", "chart.xyaxis.line") { ProgressScreen() }
            tab(.me, "Me", "person.crop.circle", badge: auth.unreadNotifications) { MeView() }
        }
        .sheet(item: $router.sheet) { route in
            NavigationStack { destination(route) }
                .environment(auth)
                .environment(router)
        }
        .fullScreenCover(item: $router.fullScreen) { route in
            NavigationStack { destination(route) }
                .environment(auth)
                .environment(router)
                .sheet(item: $router.coverSheet) { inner in
                    NavigationStack { destination(inner) }
                        .environment(auth)
                        .environment(router)
                }
        }
        .onChange(of: taps.pending) { _, data in
            guard let data else { return }
            taps.pending = nil
            router.open(notification: data)
        }
        .onAppear {
            if let data = taps.pending {
                taps.pending = nil
                router.open(notification: data)
            }
            // Straight after onboarding, once: the plan is ready, here is how to unlock all of it.
            if UserDefaults.standard.bool(forKey: "g2m-show-plans") {
                UserDefaults.standard.removeObject(forKey: "g2m-show-plans")
                if !auth.fullAccess && !auth.isStaff { router.sheet = .plans }
            }
            Task {
                // Keep this phone's push token and daily reminder up to date.
                if await Push.status() == .authorized {
                    await Push.register(ask: false)
                    await Push.saveToken()
                }
                await Push.scheduleReminder(for: auth.profile)
            }
        }
        .onAppear {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = .white
            appearance.shadowColor = UIColor(Palette.mist)
            let font = UIFont.systemFont(ofSize: 11, weight: .semibold)
            for item in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
                item.normal.titleTextAttributes = [.font: font, .foregroundColor: UIColor(Palette.slate)]
                item.selected.titleTextAttributes = [.font: font, .foregroundColor: UIColor(Palette.blue)]
                item.normal.iconColor = UIColor(Palette.slate)
                item.selected.iconColor = UIColor(Palette.blue)
                item.normal.badgeBackgroundColor = UIColor(Palette.red)
            }
            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }

    private func tab<Content: View>(_ tab: Tab, _ title: String, _ icon: String, badge: Int = 0, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: router.path(tab)) {
            content().navigationDestination(for: Route.self) { destination($0) }
        }
        .tabItem { Label(title, systemImage: icon) }
        .badge(badge)
        .tag(tab)
    }

    @ViewBuilder
    func destination(_ route: Route) -> some View {
        switch route {
        case let .flashcards(subject, topic, due, chapter, filter): FlashcardSessionView(subject: subject, topic: topic, due: due, chapter: chapter, filter: filter)
        case let .brainDump(subject, topic, chapter): BrainDumpView(subject: subject, topic: topic, chapter: chapter)
        case let .questions(subject, topic, ids, style): QuestionSessionView(subject: subject, topic: topic, ids: ids, style: style)
        case let .browseCards(subject, topic, chapter): BrowseCardsView(subject: subject, topic: topic, chapter: chapter)
        case let .browseQuestions(subject, topic): BrowseQuestionsView(subject: subject, topic: topic)
        case let .thread(id): ThreadView(threadID: id)
        case let .work(id): WorkView(assignmentID: id)
        case let .lesson(id): LessonDetailView(lessonID: id)
        case .join: JoinView()
        case .notifications: NotificationsView()
        case .settings: SettingsView()
        case .mistakes: MistakesView()
        case .plans: PlansView()
        case let .specPath(subject): SpecPathScreen(subject: subject)
        case let .checklist(subject): ChecklistView(subject: subject)
        case let .sheets(subject): SheetListView(subject: subject)
        case let .sheet(subject, page): SheetView(subject: subject, page: page)
        case .papers: PapersView()
        case let .logPaper(id): LogPaperView(editing: id)
        case let .paper(id): PaperView(id: id)
        case .examDate: ExamDateView()
        }
    }
}
