import Foundation
import Observation

/// Who is signed in, their profile, their classes and what's unread.
@MainActor
@Observable
final class AuthStore {
    private(set) var ready = false
    private(set) var session: AuthSession?
    private(set) var profile: Profile?
    private(set) var tuition: Tuition?
    private(set) var fullAccess = false
    private(set) var unreadNotifications = 0
    private(set) var loadError: String?

    @ObservationIgnored private let api = API.shared
    @ObservationIgnored private var markedActiveFor: String?

    var signedIn: Bool { session != nil }
    var userID: String? { session?.user.id }
    var email: String? { session?.user.email }
    /// Tutors and admins skip student onboarding.
    var onboarded: Bool { profile?.onboardedAt != nil || (profile != nil && profile?.isStudent == false) }
    var isStaff: Bool { profile.map { !$0.isStudent } ?? false }
    /// In a GCSE2MED class (or teaching one). Everyone sees the Lessons tab; this decides what is on it.
    var hasLessons: Bool { tuition?.tutored == true || isStaff }

    init() {
        session = api.session
        api.onSessionChange = { [weak self] session, event in
            guard let self else { return }
            let before = self.session?.user.id
            self.session = session
            if event == .signedIn, let session {
                // A real sign-in (not a restored session) shows in the tutor's activity view.
                Task { try? await self.api.from("activity_events").insert([["user_id": .string(session.user.id), "source": "app", "kind": "sign_in"]]) }
            }
            if event != .refreshed || before != session?.user.id {
                Task { await self.load() }
            }
        }
    }

    /// Called once at launch.
    func start() async {
        #if DEBUG
        await DevPreview.startFromLaunchArgument()
        session = api.session
        #endif
        guard AppConfig.configured || DevPreview.active else {
            // A session left over from the developer preview: drop it.
            if session != nil { await api.signOut() }
            session = nil
            ready = true
            return
        }
        if session != nil { await api.refresh() }
        session = api.session
        await load()
        ready = true
    }

    func refresh() async { await load() }

    private func load() async {
        guard let s = api.session else {
            profile = nil
            tuition = nil
            fullAccess = false
            unreadNotifications = 0
            loadError = nil
            return
        }
        let uid = s.user.id
        async let p: Profile? = api.from("profiles").select("*").eq("id", uid).first()
        async let t: Tuition? = try? api.rpc("my_tuition", as: Tuition?.self)
        async let a: Bool? = try? api.rpc("has_full_access", as: Bool.self)
        async let n: Int? = try? api.from("notifications").select("id").isNull("read_at").count()
        do {
            if let loaded = try await p { profile = loaded }
            loadError = nil
        } catch {
            if profile == nil { loadError = (error as? APIError)?.isNetwork == true ? "No connection. Check your internet and try again." : "Couldn't load your account. Try again." }
        }
        if let loaded = await t { tuition = loaded }
        fullAccess = await a ?? fullAccess
        unreadNotifications = await n ?? unreadNotifications
        if markedActiveFor != uid {
            // Once per app launch: mark the account active and send anything studied offline.
            markedActiveFor = uid
            Task {
                try? await api.from("profiles").eq("id", uid).update(["last_seen_at": .string(Dates.iso())])
                await Outbox.shared.flush()
            }
        }
    }

    /// Saves profile changes. Returns an error message, or nil when saved.
    func updateProfile(_ patch: Row) async -> String? {
        guard let uid = userID else { return "Sign in first" }
        var allowed = patch
        allowed["id"] = nil
        allowed["role"] = nil
        do {
            let rows: [Profile] = try await api.from("profiles").eq("id", uid).update(allowed, returning: Profile.self)
            if let p = rows.first { profile = p }
            return nil
        } catch let error as APIError where error.code == "23505" {
            return "That username is taken. Try another."
        } catch {
            return "Couldn't save. Check your connection."
        }
    }

    func signOut() async {
        // Stop pushes to this phone for the account that is leaving.
        if let token = Push.deviceToken {
            try? await api.from("push_tokens").eq("token", token).delete()
        }
        await api.signOut()
    }
}
