import Foundation
import Security

/// A small Supabase client: Auth, the database (PostgREST), Storage and Edge
/// Functions, over plain HTTPS. No third-party packages, so the project opens
/// and builds in Xcode with nothing to install.
@MainActor
final class API {
    static let shared = API()

    private(set) var session: AuthSession?
    /// Called whenever someone signs in or out, or the session is refreshed.
    var onSessionChange: ((AuthSession?, AuthEvent) -> Void)?

    private let base: URL
    private let key: String
    private let http: URLSession
    private var refreshTask: Task<AuthSession?, Never>?

    let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()
    let encoder = JSONEncoder()

    private init() {
        base = AppConfig.supabaseURL ?? URL(string: "https://not-configured.invalid")!
        key = AppConfig.supabaseKey ?? "missing"
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.waitsForConnectivity = false
        http = URLSession(configuration: config)
        session = Keychain.load()
    }

    var userID: String? { session?.user.id }

    // MARK: - Auth

    func signIn(email: String, password: String) async throws {
        let s: AuthSession = try await auth("token?grant_type=password", body: ["email": .string(email), "password": .string(password)])
        setSession(s, event: .signedIn)
    }

    /// Returns true when a session started straight away, false when the email needs confirming first.
    func signUp(email: String, password: String, fullName: String, redirectTo: URL) async throws -> Bool {
        let path = "signup?redirect_to=" + (redirectTo.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? "")
        let data = try await authRaw(path, body: [
            "email": .string(email),
            "password": .string(password),
            "data": .object(["full_name": .string(fullName)]),
        ])
        if let s = try? decoder.decode(AuthSession.self, from: data) {
            setSession(s, event: .signedIn)
            return true
        }
        // With email confirmation on, Supabase returns the user without a session.
        // An existing address comes back with no identities (so it doesn't leak who has an account).
        if let user = try? decoder.decode(AuthUser.self, from: data), let identities = user.identities, identities.isEmpty {
            throw APIError(status: 400, code: "user_already_exists", message: "already registered")
        }
        return false
    }

    func resetPassword(email: String, redirectTo: URL) async throws {
        let path = "recover?redirect_to=" + (redirectTo.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? "")
        _ = try await authRaw(path, body: ["email": .string(email)])
    }

    func signOut() async {
        if let token = session?.accessToken {
            var request = URLRequest(url: base.appendingPathComponent("auth/v1/logout"))
            request.httpMethod = "POST"
            request.setValue(key, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await sendWithResponse(request)
        }
        setSession(nil, event: .signedOut)
    }

    /// A valid access token, refreshed first if it's about to expire.
    func accessToken() async -> String? {
        guard let s = session else { return nil }
        if s.expiresAt.timeIntervalSinceNow > 60 { return s.accessToken }
        return await refresh()?.accessToken
    }

    @discardableResult
    func refresh() async -> AuthSession? {
        if let task = refreshTask { return await task.value }
        guard let refreshToken = session?.refreshToken else { return nil }
        let task = Task<AuthSession?, Never> { [weak self] in
            guard let self else { return nil }
            do {
                let s: AuthSession = try await self.auth("token?grant_type=refresh_token", body: ["refresh_token": .string(refreshToken)])
                self.setSession(s, event: .refreshed)
                return s
            } catch let error as APIError where error.status == 400 || error.status == 401 {
                // The refresh token was revoked or expired: sign out on this phone.
                self.setSession(nil, event: .signedOut)
                return nil
            } catch {
                // Offline: keep the old session and try again later.
                return self.session
            }
        }
        refreshTask = task
        let result = await task.value
        refreshTask = nil
        return result
    }

    private func setSession(_ s: AuthSession?, event: AuthEvent) {
        session = s
        if let s { Keychain.save(s) } else { Keychain.clear() }
        #if DEBUG
        if s == nil { DevPreview.active = false }
        #endif
        onSessionChange?(s, event)
    }

    private func auth<T: Decodable>(_ path: String, body: Row) async throws -> T {
        try decoder.decode(T.self, from: try await authRaw(path, body: body))
    }

    private func authRaw(_ path: String, body: Row) async throws -> Data {
        guard let url = URL(string: base.absoluteString + "/auth/v1/" + path) else { throw APIError.network }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)
        return try await send(request)
    }

    // MARK: - Database

    func from(_ table: String) -> Query { Query(api: self, table: table) }

    /// Calls a Postgres function (`supabase.rpc`).
    func rpc<T: Decodable>(_ name: String, _ params: Row = [:], as type: T.Type = T.self) async throws -> T {
        let data = try await rpcRaw(name, params)
        return try decoder.decode(T.self, from: data)
    }

    @discardableResult
    func rpcRaw(_ name: String, _ params: Row = [:]) async throws -> Data {
        var request = URLRequest(url: base.appendingPathComponent("rest/v1/rpc/\(name)"))
        request.httpMethod = "POST"
        request.httpBody = try encoder.encode(params)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await authorized(request)
    }

    // MARK: - Storage

    func upload(bucket: String, path: String, data: Data, contentType: String) async throws {
        let encoded = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        guard let url = URL(string: base.absoluteString + "/storage/v1/object/\(bucket)/\(encoded)") else { throw APIError.network }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("false", forHTTPHeaderField: "x-upsert")
        request.timeoutInterval = 120
        _ = try await authorized(request)
    }

    /// Short-lived links to private files, keyed by path.
    func signedURLs(bucket: String, paths: [String], expiresIn: Int = 3600) async throws -> [String: URL] {
        struct Signed: Decodable { var path: String?; var signedURL: String?; var error: String? }
        var request = URLRequest(url: base.appendingPathComponent("storage/v1/object/sign/\(bucket)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(["expiresIn": JSONValue.number(Double(expiresIn)), "paths": .from(paths)])
        let rows = try JSONDecoder().decode([Signed].self, from: try await authorized(request))
        var out: [String: URL] = [:]
        for row in rows {
            guard let path = row.path, let signed = row.signedURL else { continue }
            if signed.hasPrefix("file:") || signed.hasPrefix("http"), let url = URL(string: signed) {
                out[path] = url
                continue
            }
            if let url = URL(string: base.absoluteString + "/storage/v1" + (signed.hasPrefix("/") ? signed : "/" + signed)) { out[path] = url }
        }
        return out
    }

    // MARK: - Edge Functions

    func invoke(_ function: String, body: Row) async throws {
        var request = URLRequest(url: base.appendingPathComponent("functions/v1/\(function)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)
        _ = try await authorized(request)
    }

    // MARK: - Sending

    /// Sends with the user's token, refreshing and retrying once if it has expired.
    func authorized(_ request: URLRequest) async throws -> Data {
        try await authorizedWithResponse(request).0
    }

    func authorizedWithResponse(_ request: URLRequest, retry: Bool = true) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.setValue(key, forHTTPHeaderField: "apikey")
        let token = await accessToken() ?? key
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            return try await sendWithResponse(request)
        } catch let error as APIError where error.status == 401 && retry && session != nil {
            await refresh()
            return try await authorizedWithResponse(request, retry: false)
        }
    }

    func sendWithResponse(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        #if DEBUG
        if DevPreview.active { return try await DevServer.shared.handle(request) }
        #endif
        guard AppConfig.configured else { throw APIError(status: 0, code: "not_configured", message: "This build has no Supabase settings yet.") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await http.data(for: request)
        } catch {
            throw APIError.network
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.network }
        guard (200..<300).contains(http.statusCode) else { throw APIError.from(status: http.statusCode, data: data) }
        return (data, http)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        try await sendWithResponse(request).0
    }
}

enum AuthEvent { case signedIn, signedOut, refreshed }

struct AuthUser: Codable {
    struct Identity: Codable { var id: String? }
    var id: String
    var email: String?
    var identities: [Identity]?
}

struct AuthSession: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var user: AuthUser

    enum CodingKeys: String, CodingKey { case accessToken, refreshToken, expiresAt, expiresIn, user }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try c.decode(String.self, forKey: .accessToken)
        refreshToken = try c.decode(String.self, forKey: .refreshToken)
        user = try c.decode(AuthUser.self, forKey: .user)
        if let at = try? c.decode(Double.self, forKey: .expiresAt) {
            // Supabase sends seconds since 1970; our own saved copy uses the same.
            expiresAt = Date(timeIntervalSince1970: at)
        } else if let inSeconds = try? c.decode(Double.self, forKey: .expiresIn) {
            expiresAt = Date().addingTimeInterval(inSeconds)
        } else {
            expiresAt = Date().addingTimeInterval(3600)
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(accessToken, forKey: .accessToken)
        try c.encode(refreshToken, forKey: .refreshToken)
        try c.encode(expiresAt.timeIntervalSince1970, forKey: .expiresAt)
        try c.encode(user, forKey: .user)
    }
}

struct APIError: Error, LocalizedError {
    var status: Int
    var code: String?
    var message: String

    var errorDescription: String? { message }
    var isNetwork: Bool { status == -1 }

    static let network = APIError(status: -1, code: nil, message: "network")

    static func from(status: Int, data: Data) -> APIError {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = (object["code"] as? String) ?? (object["error_code"] as? String) ?? (object["code"] as? Int).map(String.init)
        let message = (object["msg"] as? String) ?? (object["message"] as? String) ?? (object["error_description"] as? String) ?? (object["error"] as? String) ?? "HTTP \(status)"
        return APIError(status: status, code: code, message: message)
    }

    /// Friendly versions of Supabase Auth errors.
    var authMessage: String {
        let m = (message + " " + (code ?? "")).lowercased()
        if m.contains("invalid login") || m.contains("invalid_credentials") { return "That email and password don't match. Check them, or reset your password." }
        if m.contains("email not confirmed") || m.contains("email_not_confirmed") { return "Confirm your email first. We sent you a link when you signed up." }
        if m.contains("already registered") || m.contains("already been registered") || m.contains("user_already_exists") { return "There's already an account with that email. Log in instead." }
        if m.contains("rate limit") || m.contains("too many") || status == 429 { return "Too many tries. Wait a few minutes and try again." }
        if isNetwork { return "No connection. Check your internet and try again." }
        if code == "not_configured" { return "This build has no Supabase settings yet. Add them to Secrets.xcconfig." }
        if m.contains("password") { return message }
        return "Something went wrong. Please try again."
    }
}

// MARK: - PostgREST queries

/// Builds a PostgREST request: `api.from("lessons").select("*").eq("id", id).fetch()`.
struct Query {
    let api: API
    let table: String
    private var items: [URLQueryItem] = []
    private var preferences: [String] = []

    init(api: API, table: String) {
        self.api = api
        self.table = table
    }

    func select(_ columns: String = "*") -> Query { adding("select", columns.replacingOccurrences(of: " ", with: "")) }
    func eq(_ column: String, _ value: String) -> Query { adding(column, "eq.\(value)") }
    func eq(_ column: String, _ value: Bool) -> Query { adding(column, "eq.\(value)") }
    func neq(_ column: String, _ value: String) -> Query { adding(column, "neq.\(value)") }
    func gte(_ column: String, _ value: String) -> Query { adding(column, "gte.\(value)") }
    func lte(_ column: String, _ value: String) -> Query { adding(column, "lte.\(value)") }
    func isNull(_ column: String) -> Query { adding(column, "is.null") }
    func `in`(_ column: String, _ values: [String]) -> Query {
        adding(column, "in.(" + values.map { "\"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" }.joined(separator: ",") + ")")
    }
    func order(_ column: String, ascending: Bool = true) -> Query { adding("order", "\(column).\(ascending ? "asc" : "desc")") }
    func limit(_ n: Int) -> Query { adding("limit", String(n)) }
    func offset(_ n: Int) -> Query { adding("offset", String(n)) }

    private func adding(_ name: String, _ value: String) -> Query {
        var copy = self
        copy.items.append(URLQueryItem(name: name, value: value))
        return copy
    }

    private func request(method: String = "GET") -> URLRequest {
        var components = URLComponents(url: (AppConfig.supabaseURL ?? URL(string: "https://not-configured.invalid")!).appendingPathComponent("rest/v1/\(table)"), resolvingAgainstBaseURL: false)!
        components.queryItems = items.isEmpty ? nil : items
        // "+" is a space in query strings; encode it so timestamps keep their offset.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var r = URLRequest(url: components.url!)
        r.httpMethod = method
        return r
    }

    /// All matching rows.
    func fetch<T: Decodable>(_ type: T.Type = T.self) async throws -> [T] {
        let data = try await api.authorized(request())
        return try api.decoder.decode([T].self, from: data)
    }

    /// The first matching row, or nil.
    func first<T: Decodable>(_ type: T.Type = T.self) async throws -> T? {
        try await limit(1).fetch(T.self).first
    }

    /// How many rows match (without downloading them).
    func count() async throws -> Int {
        var r = (items.contains { $0.name == "select" } ? self : select("id")).limit(1).request()
        r.setValue("count=exact", forHTTPHeaderField: "Prefer")
        let (_, response) = try await api.authorizedWithResponse(r)
        let range = response.value(forHTTPHeaderField: "Content-Range") ?? ""
        return Int(range.split(separator: "/").last ?? "0") ?? 0
    }

    func insert(_ rows: [Row]) async throws {
        var r = request(method: "POST")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        r.httpBody = try api.encoder.encode(rows)
        _ = try await api.authorized(r)
    }

    func upsert(_ rows: [Row]) async throws {
        var r = request(method: "POST")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        r.httpBody = try api.encoder.encode(rows)
        _ = try await api.authorized(r)
    }

    /// Updates the matching rows and returns them.
    @discardableResult
    func update<T: Decodable>(_ values: Row, returning type: T.Type) async throws -> [T] {
        var r = request(method: "PATCH")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("return=representation", forHTTPHeaderField: "Prefer")
        r.httpBody = try api.encoder.encode(values)
        return try api.decoder.decode([T].self, from: try await api.authorized(r))
    }

    func update(_ values: Row) async throws {
        var r = request(method: "PATCH")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        r.httpBody = try api.encoder.encode(values)
        _ = try await api.authorized(r)
    }

    func delete() async throws {
        _ = try await api.authorized(request(method: "DELETE"))
    }
}

extension CharacterSet {
    static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&+=?/:")
        return set
    }()
}

// MARK: - Keychain (keeps people signed in between launches)

enum Keychain {
    private static let service = "uk.gcse2med.app.session"

    static func save(_ session: AuthSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        clear()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load() -> AuthSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        let decoder = JSONDecoder()
        return try? decoder.decode(AuthSession.self, from: data)
    }

    static func clear() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(query as CFDictionary)
    }
}
