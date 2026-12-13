import SwiftUI
import Observation
import SafariServices

/// Every screen you can go to from inside the app.
enum Route: Hashable, Identifiable {
    case flashcards(SubjectID, topic: String? = nil, due: Bool = false)
    case questions(SubjectID, topic: String? = nil, ids: [String]? = nil)
    case thread(String)
    case work(String)
    case lesson(String)
    case join
    case notifications
    case settings
    case mistakes
    case leaderboard
    case plans

    var id: Self { self }

    /// Practice sessions take over the screen; the class code and plans slide up.
    var presentation: Presentation {
        switch self {
        case .flashcards, .questions: .fullScreen
        case .join, .plans: .sheet
        default: .push
        }
    }

    enum Presentation { case push, sheet, fullScreen }
}

enum Tab: String, Hashable { case today, practise, lessons, progress, me }

@MainActor
@Observable
final class Router {
    var tab: Tab = .today

    init() {
        #if DEBUG
        // Xcode scheme argument: -DevTab practise
        if let name = UserDefaults.standard.string(forKey: "DevTab"), let t = Tab(rawValue: name) { tab = t }
        #endif
    }
    var paths: [Tab: [Route]] = [:]
    var fullScreen: Route?
    var sheet: Route?
    /// A sheet opened from inside a full-screen session (e.g. Plans when the free limit is hit).
    var coverSheet: Route?

    func path(_ tab: Tab) -> Binding<[Route]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    func open(_ route: Route) {
        switch route.presentation {
        case .push:
            if fullScreen != nil { fullScreen = nil }
            if sheet != nil { sheet = nil }
            paths[tab, default: []].append(route)
        case .sheet:
            if fullScreen != nil { coverSheet = route } else { sheet = route }
        case .fullScreen:
            sheet = nil
            fullScreen = route
        }
    }

    func go(_ tab: Tab) {
        sheet = nil
        fullScreen = nil
        self.tab = tab
        paths[tab] = []
    }

    /// Where a notification opens in the app.
    func open(notification data: [String: JSONValue]?) {
        let screen = data?["screen"]?.stringValue
        let id: (String) -> String? = { data?[$0]?.stringValue }
        switch screen {
        case "lesson": if let l = id("lessonId") { go(.lessons); open(.lesson(l)) } else { go(.lessons) }
        case "thread": if let t = id("threadId") { go(.lessons); open(.thread(t)) } else { go(.lessons) }
        case "assignment": if let a = id("assignmentId") { go(.lessons); open(.work(a)) } else { go(.lessons) }
        case "submission", "tuition", "class": go(.lessons)
        default: break
        }
    }

    func hasDestination(_ data: [String: JSONValue]?) -> Bool {
        ["lesson", "thread", "assignment", "submission", "tuition", "class"].contains(data?["screen"]?.stringValue ?? "")
    }
}

// MARK: - Opening web pages (the in-app browser, like expo-web-browser)

enum Browser {
    @MainActor
    static func open(_ url: URL) {
        guard let top = topViewController() else { return }
        let safari = SFSafariViewController(url: url)
        safari.preferredControlTintColor = UIColor(Palette.blue)
        top.present(safari, animated: true)
    }

    /// Teams links open the Teams app if installed, otherwise the browser.
    @MainActor
    static func openMeeting(_ string: String) {
        guard let url = URL(string: string) else { return }
        UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { opened in
            if !opened { Task { @MainActor in open(url) } }
        }
    }

    @MainActor
    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
