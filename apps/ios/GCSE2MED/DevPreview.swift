import SwiftUI

// Developer preview (Debug builds only).
//
// Runs the whole app with no Supabase project: every request the app makes
// (sign-in, tables, RPCs, storage, functions) is answered on the phone by
// DevServer below. The flashcards and questions are the real content, read
// from apps/api/seed/*.sql, which a Debug-only build step copies into the app.
// Everything else (lessons, tutor chat, marks, progress) is sample data that
// behaves like the real backend: answers are saved, messages get replies,
// handing in work updates the Lessons tab.
//
// Release builds compile none of this: DevPreview.active is always false.

#if DEBUG

@MainActor
enum DevPreview {
    static let available = true

    enum Persona: String {
        /// Onboarded, in a class with a tutor, with a few weeks of progress.
        case tutored
        /// A brand new account: starts at onboarding, no class until a code is entered.
        case newStudent = "new"
    }

    private static let key = "g2m-dev-preview"

    static var active: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func start(_ persona: Persona) async throws {
        active = true
        DevServer.shared.reset(persona)
        do {
            try await API.shared.signIn(email: DevServer.email, password: "preview")
        } catch {
            active = false
            throw error
        }
    }

    /// Xcode scheme argument `-DevPreview tutored` (or `new`) opens straight into
    /// the preview with fresh sample data, skipping the welcome screen.
    static func startFromLaunchArgument() async {
        guard let raw = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["DevPreview"] as? String,
              let persona = Persona(rawValue: raw) else { return }
        try? await start(persona)
    }

    /// Starts the sample data again (as either persona) without leaving the preview.
    static func restart(_ persona: Persona, auth: AuthStore) async {
        DevServer.shared.reset(persona)
        await auth.refresh()
    }
}

// MARK: - Entry and exit

/// "Developer preview" on the welcome screen.
struct DevPreviewButton: View {
    @State private var choosing = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: Space.xs) {
            Button { choosing = true } label: {
                Label("Developer preview", systemImage: "hammer")
                    .font(.custom(FontName.bold, size: 14))
                    .foregroundStyle(Palette.onInkMuted)
                    .padding(.vertical, Space.xs)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PressStyle())
            if let error { Txt(error, .small, color: Palette.red, align: .center) }
        }
        .confirmationDialog("Developer preview", isPresented: $choosing, titleVisibility: .visible) {
            Button("Tutored student (full sample data)") { start(.tutored) }
            Button("New student (starts at onboarding)") { start(.newStudent) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Runs the app on sample data and the real flashcards and questions, without Supabase. Debug builds only.")
        }
    }

    private func start(_ persona: DevPreview.Persona) {
        Task {
            do { try await DevPreview.start(persona) } catch { self.error = error.localizedDescription }
        }
    }
}

/// Shown on the Me tab while the preview is running.
struct DevPreviewSection: View {
    @Environment(AuthStore.self) private var auth
    @State private var busy = false

    var body: some View {
        if DevPreview.active {
            CardBox(tone: .highlight, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Txt("Developer preview", .heading)
                    Txt("Sample data, saved on this phone only. Nothing is sent to Supabase. Any class code works.", .small, color: Palette.slate)
                }
                .padding(.bottom, Space.xs)
                Rule()
                RowView(icon: "arrow.counterclockwise", title: "Restart as tutored student") { restart(.tutored) }
                Rule()
                RowView(icon: "person.badge.plus", title: "Restart as new student", subtitle: "Goes back to onboarding") { restart(.newStudent) }
                Rule()
                RowView(icon: "xmark.circle", title: "Leave preview", tint: Palette.red) { Task { await auth.signOut() } }
            }
            .disabled(busy)
        }
    }

    private func restart(_ persona: DevPreview.Persona) {
        busy = true
        Task {
            await DevPreview.restart(persona, auth: auth)
            busy = false
        }
    }
}

// MARK: - The fake backend

@MainActor
final class DevServer {
    static let shared = DevServer()

    static let email = "preview@gcse2med.dev"
    static let me = "00000000-0000-4000-8000-0000000000a1"
    static let tutor = "00000000-0000-4000-8000-0000000000b1"
    static let classID = "00000000-0000-4000-8000-0000000000c1"
    static let directThread = "00000000-0000-4000-8000-0000000000d1"
    static let announcements = "00000000-0000-4000-8000-0000000000d2"

    private(set) var persona: DevPreview.Persona
    private var tables: [String: [Row]] = [:]
    private var needsSeed = false
    private var seeding: Task<Void, Never>?
    private static var contentTask: Task<[String: [Row]], Never>?

    private let dir: URL
    private var stateURL: URL { dir.appendingPathComponent("state.json") }
    private var uploadsURL: URL { dir.appendingPathComponent("uploads", isDirectory: true) }

    private init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DevPreview", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        persona = DevPreview.Persona(rawValue: UserDefaults.standard.string(forKey: "g2m-dev-persona") ?? "") ?? .tutored
        if let data = try? Data(contentsOf: dir.appendingPathComponent("state.json")),
           let saved = try? JSONDecoder().decode([String: [Row]].self, from: data) {
            tables = saved
        } else {
            needsSeed = true
        }
    }

    func reset(_ persona: DevPreview.Persona) {
        self.persona = persona
        UserDefaults.standard.set(persona.rawValue, forKey: "g2m-dev-persona")
        tables = [:]
        needsSeed = true
        try? FileManager.default.removeItem(at: stateURL)
        try? FileManager.default.removeItem(at: uploadsURL)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tables) { try? data.write(to: stateURL, options: .atomic) }
    }

    /// The real content, parsed once from the bundled seed SQL (off the main thread).
    private func content() async -> [String: [Row]] {
        if let task = Self.contentTask { return await task.value }
        let task = Task.detached(priority: .userInitiated) { SeedSQL.loadBundled() }
        Self.contentTask = task
        return await task.value
    }

    private func ensureSeeded() async {
        guard needsSeed else { return }
        if let seeding { return await seeding.value }
        let task = Task { await self.seed() }
        seeding = task
        await task.value
        seeding = nil
        needsSeed = false
    }

    // MARK: Requests

    func handle(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try? await Task.sleep(for: .milliseconds(120)) // so loading states still show
        guard let url = request.url else { throw APIError.network }
        let path = url.path
        let method = request.httpMethod ?? "GET"
        let isJSON = request.value(forHTTPHeaderField: "Content-Type")?.contains("json") ?? false
        let body = isJSON ? request.httpBody.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) } : nil

        if path.hasPrefix("/auth/v1/") { return reply(auth(String(path.dropFirst("/auth/v1/".count))), url) }
        if path.hasPrefix("/storage/v1/object/") { return reply(storage(String(path.dropFirst("/storage/v1/object/".count)), body: body, data: request.httpBody), url) }
        if path.hasPrefix("/functions/v1/") {
            if path.hasSuffix("delete-account") { reset(persona) }
            return reply(.object([:]), url)
        }
        guard path.hasPrefix("/rest/v1/") else { throw APIError(status: 404, code: nil, message: "Not in the preview: \(path)") }
        await ensureSeeded()
        let rest = String(path.dropFirst("/rest/v1/".count))
        if rest.hasPrefix("rpc/") { return reply(try await rpc(String(rest.dropFirst(4)), body?.objectValue ?? [:]), url) }

        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let prefer = request.value(forHTTPHeaderField: "Prefer") ?? ""
        let returning = prefer.contains("return=representation")
        switch method {
        case "GET":
            let all = await rows(rest).filter { passes($0, items) }
            let offset = Int(items.first { $0.name == "offset" }?.value ?? "") ?? 0
            let limit = Int(items.first { $0.name == "limit" }?.value ?? "") ?? .max
            let page = embed(Array(sort(all, items).dropFirst(offset).prefix(limit)), select: items.first { $0.name == "select" }?.value)
            let range = page.isEmpty ? "*/\(all.count)" : "\(offset)-\(offset + page.count - 1)/\(all.count)"
            return try encoded(page, url, headers: ["Content-Range": range])
        case "POST":
            let incoming = body?.arrayValue?.compactMap(\.objectValue) ?? body?.objectValue.map { [$0] } ?? []
            let written = insert(rest, incoming, upsert: prefer.contains("merge-duplicates"))
            return returning ? try encoded(written, url, status: 201) : reply(Data(), url, status: 201)
        case "PATCH":
            let values = body?.objectValue ?? [:]
            var list = tables[rest] ?? []
            var changed: [Row] = []
            for i in list.indices where passes(list[i], items) {
                list[i].merge(values) { _, new in new }
                changed.append(list[i])
            }
            tables[rest] = list
            save()
            return returning ? try encoded(changed, url) : reply(Data(), url, status: 204)
        case "DELETE":
            tables[rest]?.removeAll { passes($0, items) }
            save()
            return reply(Data(), url, status: 204)
        default:
            throw APIError(status: 405, code: nil, message: "Method not allowed")
        }
    }

    private func reply(_ value: JSONValue, _ url: URL) -> (Data, HTTPURLResponse) {
        reply((try? JSONEncoder().encode(value)) ?? Data(), url)
    }

    private func reply(_ data: Data, _ url: URL, status: Int = 200, headers: [String: String] = [:]) -> (Data, HTTPURLResponse) {
        (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers.merging(["Content-Type": "application/json"]) { a, _ in a })!)
    }

    private func encoded(_ rows: [Row], _ url: URL, status: Int = 200, headers: [String: String] = [:]) throws -> (Data, HTTPURLResponse) {
        reply(try JSONEncoder().encode(rows), url, status: status, headers: headers)
    }

    // MARK: Auth and storage

    private func auth(_ path: String) -> JSONValue {
        if path.hasPrefix("token") || path.hasPrefix("signup") {
            return .object([
                "access_token": "dev-preview", "refresh_token": "dev-preview", "token_type": "bearer", "expires_in": 86_400,
                "user": .object(["id": .string(Self.me), "email": .string(Self.email), "identities": .array([.object(["id": "preview"])])]),
            ])
        }
        return .object([:])
    }

    private func storage(_ path: String, body: JSONValue?, data: Data?) -> JSONValue {
        if path.hasPrefix("sign/") {
            let bucket = String(path.dropFirst("sign/".count))
            let paths = body?.objectValue?["paths"]?.arrayValue?.compactMap(\.stringValue) ?? []
            return .array(paths.map { p in
                let file = uploadsURL.appendingPathComponent(bucket).appendingPathComponent(p)
                return .object(["path": .string(p), "signedURL": FileManager.default.fileExists(atPath: file.path) ? .string(file.absoluteString) : .null])
            })
        }
        let file = uploadsURL.appendingPathComponent(path)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data?.write(to: file)
        return .object(["Key": .string(path)])
    }

    // MARK: Tables

    private func rows(_ table: String) async -> [Row] {
        if table.hasPrefix("content_") { return await content()[table] ?? [] }
        if table == "topic_status" { return topicStatus() }
        return tables[table] ?? []
    }

    private static let conflictKeys: [String: [String]] = [
        "card_progress": ["user_id", "card_id"],
        "push_tokens": ["token"],
        "thread_reads": ["thread_id"],
    ]

    @discardableResult
    private func insert(_ table: String, _ incoming: [Row], upsert: Bool = false) -> [Row] {
        var list = tables[table] ?? []
        var written: [Row] = []
        let keys = Self.conflictKeys[table] ?? ["id"]
        for var row in incoming {
            let now = JSONValue.string(Dates.iso())
            if row["created_at"] == nil { row["created_at"] = now }
            switch table {
            case "question_attempts": if row["answered_at"] == nil { row["answered_at"] = now }
            case "activity_events": if row["occurred_at"] == nil { row["occurred_at"] = now }
            case "messages": if row["sender_id"] == nil { row["sender_id"] = .string(Self.me) }
            default: break
            }
            if upsert, let i = list.firstIndex(where: { e in keys.allSatisfy { Self.text(e[$0]) != nil && Self.text(e[$0]) == Self.text(row[$0]) } }) {
                list[i].merge(row) { _, new in new }
                written.append(list[i])
            } else {
                if row["id"] == nil { row["id"] = .string(UUID().uuidString.lowercased()) }
                list.append(row)
                written.append(row)
            }
        }
        tables[table] = list
        save()
        if table == "messages" { for row in written { replyLater(to: row) } }
        return written
    }

    /// The tutor answers a direct message a few seconds later, so polling and
    /// unread badges can be seen working.
    private func replyLater(to message: Row) {
        guard Self.text(message["sender_id"]) == Self.me, Self.text(message["thread_id"]) == Self.directThread else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            let body = "Thanks, got it. I'll go through this with you in our next lesson."
            insert("messages", [["thread_id": .string(Self.directThread), "sender_id": .string(Self.tutor), "body": .string(body), "attachments": .array([])]])
            insert("notifications", [[
                "user_id": .string(Self.me), "kind": "message", "title": "New message from Priya Shah", "body": .string(body),
                "data": .object(["screen": "thread", "threadId": .string(Self.directThread)]), "read_at": .null,
            ]])
        }
    }

    /// Mirrors the topic_status view: accuracy per topic from question attempts.
    private func topicStatus() -> [Row] {
        var groups: [String: (subject: String, topic: String, attempts: Int, correct: Int)] = [:]
        for a in tables["question_attempts"] ?? [] {
            guard let subject = Self.text(a["subject"]), let topic = Self.text(a["topic"]) else { continue }
            var g = groups["\(subject)|\(topic)"] ?? (subject, topic, 0, 0)
            g.attempts += 1
            if a["correct"]?.boolValue == true { g.correct += 1 }
            groups["\(subject)|\(topic)"] = g
        }
        return groups.values.sorted { ($0.subject, $0.topic) < ($1.subject, $1.topic) }.map { g in
            let pct = (Double(g.correct) / Double(max(g.attempts, 1)) * 100).rounded()
            let status = pct >= 80 && g.attempts >= 3 ? "secure" : pct >= 50 ? "getting_there" : "weak"
            return [
                "user_id": .string(Self.me), "subject": .string(g.subject), "topic": .string(g.topic),
                "attempts": .number(Double(g.attempts)), "correct": .number(Double(g.correct)), "accuracy_pct": .number(pct),
                "cards_seen": .null, "flashcard_best_pct": .null, "status": .string(status),
            ]
        }
    }

    // MARK: Filters, ordering, embedding (a small PostgREST)

    private static let reserved: Set<String> = ["select", "order", "limit", "offset", "on_conflict", "columns"]

    private func passes(_ row: Row, _ items: [URLQueryItem]) -> Bool {
        items.allSatisfy { item in
            guard !Self.reserved.contains(item.name), let v = item.value, let dot = v.firstIndex(of: ".") else { return true }
            return Self.matches(row[item.name], op: String(v[..<dot]), arg: String(v[v.index(after: dot)...]))
        }
    }

    static func text(_ v: JSONValue?) -> String? {
        switch v {
        case .string(let s)?: s
        case .number?, .bool?: v?.stringValue
        default: nil
        }
    }

    private static func matches(_ v: JSONValue?, op: String, arg: String) -> Bool {
        let isNull = v == nil || v == .null
        switch op {
        case "eq": return text(v) == arg
        case "neq": return !isNull && text(v) != arg
        case "is": return arg == "null" ? isNull : text(v) == arg
        case "in":
            let list = arg.trimmingCharacters(in: CharacterSet(charactersIn: "()")).split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            return text(v).map(list.contains) ?? false
        case "gt", "gte", "lt", "lte":
            guard let t = text(v) else { return false }
            let c = compare(t, arg)
            switch op {
            case "gt": return c == .orderedDescending
            case "gte": return c != .orderedAscending
            case "lt": return c == .orderedAscending
            default: return c != .orderedDescending
            }
        default: return true
        }
    }

    private static func compare(_ a: String, _ b: String) -> ComparisonResult {
        if let x = Double(a), let y = Double(b) { return x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame }
        if a.count >= 10, b.count >= 10, a.dropFirst(4).first == "-", let x = Dates.parse(a), let y = Dates.parse(b) {
            return x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame
        }
        return a.compare(b)
    }

    private static func compare(_ a: JSONValue?, _ b: JSONValue?) -> ComparisonResult? {
        if case .number(let x)? = a, case .number(let y)? = b { return x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame }
        guard let x = text(a), let y = text(b) else { return nil }
        return compare(x, y)
    }

    private func sort(_ rows: [Row], _ items: [URLQueryItem]) -> [Row] {
        let keys: [(column: String, ascending: Bool)] = items.filter { $0.name == "order" }
            .flatMap { ($0.value ?? "").split(separator: ",") }
            .map { part in
                let bits = part.split(separator: ".")
                return (String(bits[0]), !(bits.count > 1 && bits[1] == "desc"))
            }
        guard !keys.isEmpty else { return rows }
        return rows.enumerated().sorted { a, b in
            for key in keys {
                let (x, y) = (a.element[key.column], b.element[key.column])
                let xNull = Self.text(x) == nil, yNull = Self.text(y) == nil
                if xNull && yNull { continue }
                // Postgres puts nulls last when ascending, first when descending.
                if xNull { return !key.ascending }
                if yNull { return key.ascending }
                guard let c = Self.compare(x, y), c != .orderedSame else { continue }
                return key.ascending ? c == .orderedAscending : c == .orderedDescending
            }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// select=*,classes(name) attaches the related row, like PostgREST.
    private func embed(_ rows: [Row], select: String?) -> [Row] {
        guard let select, select.contains("(") else { return rows }
        var parts: [String] = []
        var depth = 0
        var current = ""
        for ch in select {
            if ch == "(" { depth += 1 } else if ch == ")" { depth -= 1 }
            if ch == ",", depth == 0 { parts.append(current); current = "" } else { current.append(ch) }
        }
        parts.append(current)
        let embeds: [(table: String, columns: [String])] = parts.compactMap { p in
            guard let open = p.firstIndex(of: "("), p.hasSuffix(")") else { return nil }
            return (String(p[..<open]), p[p.index(after: open)..<p.index(before: p.endIndex)].split(separator: ",").map(String.init))
        }
        return rows.map { row in
            var out = row
            for e in embeds {
                let fk = (e.table.hasSuffix("sses") ? String(e.table.dropLast(2)) : String(e.table.dropLast())) + "_id"
                let target = (tables[e.table] ?? []).first { Self.text($0["id"]) != nil && Self.text($0["id"]) == Self.text(row[fk]) }
                out[e.table] = target.map { t in .object(e.columns.contains("*") ? t : t.filter { e.columns.contains($0.key) }) } ?? .null
            }
            return out
        }
    }

    // MARK: RPCs

    private var isMember: Bool {
        (tables["class_members"] ?? []).contains { Self.text($0["user_id"]) == Self.me }
    }

    private var theClass: Row { tables["classes"]?.first ?? [:] }

    private func rpc(_ name: String, _ args: Row) async throws -> JSONValue {
        switch name {
        case "content_version":
            return "dev-preview-1"
        case "has_full_access":
            return true
        case "my_tuition":
            return myTuition()
        case "my_threads":
            return .array(myThreads().map(JSONValue.object))
        case "mark_thread_read":
            insert("thread_reads", [["thread_id": args["p_thread"] ?? .null, "read_at": .string(Dates.iso())]], upsert: true)
            return .null
        case "direct_thread":
            return .string(Self.directThread)
        case "submit_work":
            let id = Self.text(args["p_assignment"]) ?? ""
            let existing = (tables["submissions"] ?? []).first { Self.text($0["assignment_id"]) == id && Self.text($0["student_id"]) == Self.me }
            insert("submissions", [[
                "id": existing?["id"] ?? .string(UUID().uuidString.lowercased()), "assignment_id": .string(id), "student_id": .string(Self.me),
                "status": "submitted", "note": args["p_note"] ?? .null, "files": args["p_files"] ?? .array([]),
                "submitted_at": .string(Dates.iso()), "mark": .null, "feedback": .null, "mistake_types": .null, "marked_at": .null,
            ]], upsert: true)
            return .null
        case "redeem_join_code":
            let className = theClass["name"] ?? "Year 11 Chemistry"
            if isMember { return .object(["ok": true, "already": true, "kind": "class", "class_name": className]) }
            insert("class_members", [["class_id": .string(Self.classID), "user_id": .string(Self.me), "role": "student"]])
            insert("notifications", [[
                "user_id": .string(Self.me), "kind": "joined_class", "title": .string("You joined \(className.stringValue ?? "your class")"),
                "body": "Your lessons, messages and work are in the Lessons tab.", "data": .object(["screen": "tuition"]), "read_at": .null,
            ]])
            return .object(["ok": true, "kind": "class", "class_name": className])
        case "leaderboard_week":
            return leaderboard(metric: Self.text(args["p_metric"]) ?? "questions")
        default:
            print("[DevPreview] No sample answer for rpc \(name)")
            throw APIError(status: 404, code: "PGRST202", message: "The preview has no \(name).")
        }
    }

    private func myTuition() -> JSONValue {
        guard isMember else {
            return .object(["tutored": false, "classes": .array([]), "next_lesson": .null, "work_due": 0, "unread_messages": 0])
        }
        let cls = theClass
        let now = Dates.iso()
        let next = (tables["lessons"] ?? [])
            .filter { Self.text($0["status"]) == "scheduled" && Self.compare(Self.text($0["ends_at"]) ?? "", now) == .orderedDescending }
            .sorted { (Self.text($0["starts_at"]) ?? "") < (Self.text($1["starts_at"]) ?? "") }
            .first
        let handedIn = Set((tables["submissions"] ?? []).filter { Self.text($0["student_id"]) == Self.me }.compactMap { Self.text($0["assignment_id"]) })
        let due = (tables["assignments"] ?? []).filter { $0["archived"]?.boolValue != true && !handedIn.contains(Self.text($0["id"]) ?? "") }.count
        let unread = myThreads().reduce(0) { $0 + Int($1["unread"]?.stringValue ?? "0")! }
        return .object([
            "tutored": true,
            "classes": .array([.object([
                "id": cls["id", default: .null], "name": cls["name", default: .null], "subject": cls["subject", default: .null],
                "level": cls["level", default: .null], "meeting_url": cls["meeting_url", default: .null],
                "tutors": .array([.object(["id": .string(Self.tutor), "name": "Priya Shah"])]),
                "direct_thread_id": .string(Self.directThread), "announcements_thread_id": .string(Self.announcements),
            ])]),
            "next_lesson": next.map { l in
                .object([
                    "id": l["id", default: .null], "class_id": l["class_id", default: .null], "starts_at": l["starts_at", default: .null],
                    "ends_at": l["ends_at", default: .null], "title": l["title", default: .null], "topic": l["topic", default: .null],
                    "meeting_url": cls["meeting_url", default: .null], "class_name": cls["name", default: .null],
                ])
            } ?? .null,
            "work_due": .number(Double(due)),
            "unread_messages": .number(Double(unread)),
        ])
    }

    private func myThreads() -> [Row] {
        guard isMember else { return [] }
        let cls = theClass
        return (tables["threads"] ?? []).map { t in
            let id = Self.text(t["id"]) ?? ""
            let messages = (tables["messages"] ?? []).filter { Self.text($0["thread_id"]) == id }.sorted { (Self.text($0["created_at"]) ?? "") < (Self.text($1["created_at"]) ?? "") }
            let readAt = (tables["thread_reads"] ?? []).first { Self.text($0["thread_id"]) == id }.flatMap { Self.text($0["read_at"]) }
            let unread = messages.filter { m in
                Self.text(m["sender_id"]) != Self.me && (readAt == nil || Self.compare(Self.text(m["created_at"]) ?? "", readAt!) == .orderedDescending)
            }.count
            return [
                "id": .string(id), "class_id": cls["id", default: .null], "class_name": cls["name", default: .null], "subject": cls["subject", default: .null],
                "kind": t["kind", default: .null], "last_message_at": messages.last?["created_at"] ?? .null, "last_message": messages.last?["body"] ?? .null,
                "unread": .number(Double(unread)), "student_name": .null,
            ]
        }
    }

    private func leaderboard(metric: String) -> JSONValue {
        let monday = Self.london.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        let since = Dates.iso(monday)
        let after: (JSONValue?) -> Bool = { Self.compare(Self.text($0) ?? "", since) != .orderedAscending }
        let attempts = (tables["question_attempts"] ?? []).filter { after($0["answered_at"]) }
        let mine: Int
        switch metric {
        case "cards":
            mine = (tables["activity_events"] ?? []).filter { Self.text($0["kind"]) == "flashcards" && after($0["occurred_at"]) }
                .reduce(0) { $0 + Int(Self.text($1["count"]) ?? "0")! }
        case "growth":
            mine = Set(attempts.compactMap { Self.text($0["topic"]) }).count
        default:
            mine = attempts.count
        }
        let others: [(String, [String: Int])] = [
            ("medic_maya", ["questions": 142, "cards": 310, "growth": 11]),
            ("bio_ben", ["questions": 118, "cards": 260, "growth": 9]),
            ("zara.k", ["questions": 96, "cards": 180, "growth": 8]),
            ("ollie_revises", ["questions": 61, "cards": 205, "growth": 6]),
            ("hana_s", ["questions": 44, "cards": 95, "growth": 5]),
            ("jamal07", ["questions": 23, "cards": 70, "growth": 3]),
        ]
        var entries = others.map { (name: $0.0, value: $0.1[metric] ?? 0, me: false) }
        let profile = tables["profiles"]?.first { Self.text($0["id"]) == Self.me }
        if let username = Self.text(profile?["username"]), profile?["leaderboard_opt_out"]?.boolValue != true {
            entries.append((username, mine, true))
        }
        entries.sort { $0.value > $1.value }
        return .array(entries.enumerated().map { i, e in
            .object(["rank": .number(Double(i + 1)), "username": .string(e.name), "value": .number(Double(e.value)), "is_me": .bool(e.me)])
        })
    }

    // MARK: Sample data

    private static let london: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        c.firstWeekday = 2
        return c
    }()

    /// A time `days` from today, London time.
    private func at(_ days: Int, _ hour: Int, _ minute: Int = 0) -> JSONValue {
        let day = Self.london.date(byAdding: .day, value: days, to: Self.london.startOfDay(for: Date()))!
        return .string(Dates.iso(Self.london.date(bySettingHour: hour, minute: minute, second: 0, of: day)!))
    }

    private func ago(hours: Double) -> JSONValue { .string(Dates.iso(Date().addingTimeInterval(-hours * 3600))) }

    private func seed() async {
        let content = await content()
        let tutored = persona == .tutored
        let me = JSONValue.string(Self.me), tutor = JSONValue.string(Self.tutor), cls = JSONValue.string(Self.classID)
        var t: [String: [Row]] = [:]

        t["profiles"] = [
            [
                "id": me, "role": "student", "full_name": "Sam Taylor", "username": tutored ? "sam_t" : .null,
                "year_group": tutored ? 11 : .null, "exam_board": tutored ? "aqa" : .null,
                "subjects": tutored ? .from(["maths", "biology", "chemistry", "physics"]) : .array([]),
                "science_route": "combined", "maths_tier": "higher", "first_exam_date": tutored ? "2027-05-10" : .null,
                "daily_goal_minutes": 20, "reminder_time": "17:30", "leaderboard_opt_out": false,
                "onboarding": tutored ? .object(["scienceTier": "H"]) : .object([:]),
                "onboarded_at": tutored ? ago(hours: 24 * 30) : .null,
            ],
            ["id": tutor, "role": "tutor", "full_name": "Priya Shah", "username": .null],
        ]
        t["classes"] = [["id": cls, "name": "Year 11 Chemistry", "subject": "chemistry", "level": "Higher", "meeting_url": "https://example.com/lesson"]]
        t["class_members"] = tutored ? [["class_id": cls, "user_id": me, "role": "student"]] : []

        let past = "00000000-0000-4000-8000-0000000000e1", next = "00000000-0000-4000-8000-0000000000e2"
        t["lessons"] = [
            ["id": .string(past), "class_id": cls, "starts_at": at(-7, 17), "ends_at": at(-7, 18), "status": "completed",
             "title": "Atomic structure recap", "topic": "Atomic structure", "meeting_url": .null,
             "notes": "We went over isotopes and relative atomic mass. Finish the moles sheet before next week."],
            ["id": .string(next), "class_id": cls, "starts_at": at(1, 17), "ends_at": at(1, 18), "status": "scheduled",
             "title": "Moles and concentration", "topic": "Quantitative chemistry", "meeting_url": .null, "notes": .null],
            ["id": "00000000-0000-4000-8000-0000000000e3", "class_id": cls, "starts_at": at(4, 17), "ends_at": at(4, 18), "status": "cancelled",
             "title": "Bonding", "topic": "Bonding, structure and properties", "meeting_url": .null, "notes": .null],
            ["id": "00000000-0000-4000-8000-0000000000e4", "class_id": cls, "starts_at": at(8, 17), "ends_at": at(8, 18), "status": "scheduled",
             "title": "Rates of reaction", "topic": "Rate and extent of chemical change", "meeting_url": .null, "notes": .null],
        ]

        let marked = "00000000-0000-4000-8000-0000000000f2"
        t["assignments"] = [
            ["id": "00000000-0000-4000-8000-0000000000f1", "class_id": cls, "lesson_id": .string(past), "title": "Moles practice sheet", "kind": "homework",
             "instructions": "Answer questions 1 to 12. Show your working for every calculation.", "topics": .from(["Quantitative chemistry"]),
             "max_mark": 20, "due_at": at(2, 21), "created_at": at(-7, 18), "archived": false],
            ["id": .string(marked), "class_id": cls, "lesson_id": .null, "title": "Atomic structure test", "kind": "test",
             "instructions": "30 minutes, no notes.", "topics": .from(["Atomic structure"]), "max_mark": 30,
             "due_at": at(-10, 21), "created_at": at(-14, 17), "archived": false],
            ["id": "00000000-0000-4000-8000-0000000000f3", "class_id": cls, "lesson_id": .string(next), "title": "Bonding past paper", "kind": "past_paper",
             "instructions": "Paper 1, questions 3 to 6.", "topics": .from(["Bonding, structure and properties"]), "max_mark": 40,
             "due_at": at(9, 21), "created_at": ago(hours: 20), "archived": false],
        ]
        t["submissions"] = tutored ? [[
            "id": "00000000-0000-4000-8000-0000000000f9", "assignment_id": .string(marked), "student_id": me, "status": "marked",
            "note": .null, "files": .array([]), "submitted_at": at(-11, 19), "mark": 24, "marked_at": at(-6, 10),
            "feedback": "Strong work on electron configurations. Two marks lost on question 7: say \"number of protons\" rather than \"atomic number\" when you explain isotopes.",
            "mistake_types": .from(["exam"]),
        ]] : []

        t["threads"] = [
            ["id": .string(Self.directThread), "class_id": cls, "student_id": me, "kind": "direct"],
            ["id": .string(Self.announcements), "class_id": cls, "student_id": .null, "kind": "announcements"],
        ]
        let direct = JSONValue.string(Self.directThread), news = JSONValue.string(Self.announcements)
        t["messages"] = [
            ["id": "m1", "thread_id": direct, "sender_id": tutor, "body": "Hi Sam, great work on moles today. Have a go at the practice sheet before our next lesson.", "attachments": .array([]), "created_at": ago(hours: 50)],
            ["id": "m2", "thread_id": direct, "sender_id": me, "body": "Thanks! Could we go over titrations next time?", "attachments": .array([]), "created_at": ago(hours: 49)],
            ["id": "m3", "thread_id": direct, "sender_id": tutor, "body": "Yes, we'll do titrations tomorrow. Send me a photo if you get stuck on the sheet.", "attachments": .array([]), "created_at": ago(hours: 3)],
            ["id": "m4", "thread_id": news, "sender_id": tutor, "body": "Mock exams start on 11 January. Bring a calculator and a black pen to every lesson from now on.", "attachments": .array([]), "created_at": ago(hours: 26)],
        ]
        t["thread_reads"] = [["thread_id": direct, "read_at": ago(hours: 48)]]

        t["notifications"] = tutored ? [
            ["id": "n1", "user_id": me, "kind": "message", "title": "New message from Priya Shah", "body": "Yes, we'll do titrations tomorrow. Send me a photo if you get stuck on the sheet.",
             "data": .object(["screen": "thread", "threadId": direct]), "created_at": ago(hours: 3), "read_at": .null],
            ["id": "n2", "user_id": me, "kind": "announcement", "title": "Mock exams start on 11 January", "body": "Bring a calculator and a black pen to every lesson.",
             "data": .object(["screen": "thread", "threadId": news]), "created_at": ago(hours: 26), "read_at": .null],
            ["id": "n3", "user_id": me, "kind": "lesson_scheduled", "title": "Lesson booked: Moles and concentration", "body": "Tomorrow at 17:00",
             "data": .object(["screen": "lesson", "lessonId": .string(next)]), "created_at": ago(hours: 60), "read_at": ago(hours: 55)],
            ["id": "n4", "user_id": me, "kind": "work_marked", "title": "Your Atomic structure test was marked", "body": "24/30. Priya Shah left feedback.",
             "data": .object(["screen": "assignment", "assignmentId": .string(marked)]), "created_at": ago(hours: 24 * 6), "read_at": ago(hours: 24 * 6 - 2)],
        ] : []

        if tutored {
            t["question_attempts"] = sampleAttempts(content["content_questions"] ?? [])
            t["card_progress"] = sampleCards(content["content_flashcards"] ?? [])
            var events: [Row] = []
            for (i, day) in [-1, -2, -3, -4, -6, -8, -9, -11].enumerated() {
                events.append(["id": .string("ev-c\(i)"), "user_id": me, "source": "app", "kind": "flashcards", "subject": "chemistry",
                               "count": .number(Double(12 + i * 2)), "correct": .number(Double(9 + i)), "duration_sec": 420, "occurred_at": at(day, 17, 40)])
                events.append(["id": .string("ev-q\(i)"), "user_id": me, "source": "app", "kind": "questions", "subject": "maths",
                               "count": .number(Double(5 + i % 4)), "correct": .number(Double(3 + i % 3)), "duration_sec": 600, "occurred_at": at(day, 18, 5)])
            }
            t["activity_events"] = events
        }
        tables = t
        save()
    }

    /// Five questions from each of four topics per subject, with a mix of
    /// right and wrong answers so the topic map and mistake bank have something to show.
    private func sampleAttempts(_ questions: [Row]) -> [Row] {
        var out: [Row] = []
        let rates = [0.2, 0.6, 1.0, 0.4]
        let mistakes: [JSONValue] = ["knowledge", "exam", "careless"]
        var n = 0
        for subject in ["maths", "biology", "chemistry", "physics"] {
            let mine = questions.filter { Self.text($0["subject"]) == subject }
            var topics: [String] = []
            for q in mine { if let topic = Self.text(q["topic"]), !topics.contains(topic) { topics.append(topic) } }
            for (ti, topic) in topics.prefix(4).enumerated() {
                for (qi, q) in mine.filter({ Self.text($0["topic"]) == topic }).prefix(5).enumerated() {
                    let correct = Double(qi) < rates[ti] * 5
                    out.append([
                        "id": .string("qa-\(n)"), "user_id": .string(Self.me), "source": "app", "subject": .string(subject), "topic": .string(topic),
                        "question_id": q["id", default: .null], "correct": .bool(correct), "confident": correct ? true : (n % 2 == 0 ? true : .null),
                        "mistake_type": correct ? .null : mistakes[n % 3], "answered_at": ago(hours: Double(6 + (n * 7) % (24 * 12))),
                    ])
                    n += 1
                }
            }
        }
        return out
    }

    /// Thirty cards per science, spread across the boxes, some due today.
    private func sampleCards(_ cards: [Row]) -> [Row] {
        var out: [Row] = []
        for subject in ["biology", "chemistry", "physics"] {
            let mine = cards.filter { Self.text($0["subject"]) == subject && Self.text($0["board"]) == "aqa" }.prefix(30)
            for (i, c) in mine.enumerated() {
                let box = i % 5 + 1
                out.append([
                    "user_id": .string(Self.me), "subject": .string(subject), "card_id": c["id", default: .null], "topic": c["topic", default: .null],
                    "box": .number(Double(box)), "reviews": .number(Double(box)), "lapses": .number(Double(i % 3 == 0 ? 1 : 0)),
                    "last_result": box == 1 ? "again" : "good", "due_at": i % 3 == 0 ? ago(hours: 20) : at(box * 3, 9), "updated_at": ago(hours: 30),
                ])
            }
        }
        return out
    }
}

// MARK: - Reading the seed SQL

/// Reads apps/api/seed/*.sql (copied into Debug builds as PreviewContent/).
/// It only understands the format scripts/lib/content-rows.mjs writes:
/// `insert into public.<table> (<columns>) values (...), (...) on conflict ...;`
enum SeedSQL {
    static func loadBundled() -> [String: [Row]] {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("PreviewContent"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            print("[DevPreview] No PreviewContent folder in the app. Is this a Debug build?")
            return [:]
        }
        var out: [String: [Row]] = [:]
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension == "sql" {
            if let data = try? Data(contentsOf: file) { parse([UInt8](data), into: &out) }
        }
        return out
    }

    private static let quote = UInt8(ascii: "'")

    static func parse(_ b: [UInt8], into out: inout [String: [Row]]) {
        let marker = Array("insert into public.".utf8)
        var i = 0
        while let start = find(marker, in: b, from: i) {
            i = start + marker.count
            let nameStart = i
            while b[i] != UInt8(ascii: " ") { i += 1 }
            let table = String(decoding: b[nameStart..<i], as: UTF8.self)
            while b[i] != UInt8(ascii: "(") { i += 1 }
            let columnStart = i + 1
            while b[i] != UInt8(ascii: ")") { i += 1 }
            let columns = String(decoding: b[columnStart..<i], as: UTF8.self).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            i += 1
            while i < b.count, b[i] != UInt8(ascii: "(") { i += 1 } // past "values"
            var rows: [Row] = []
            while i < b.count, b[i] == UInt8(ascii: "(") {
                i += 1
                var row: Row = [:]
                for column in columns {
                    skipSpace(b, &i)
                    row[column] = value(b, &i)
                    skipSpace(b, &i)
                    if b[i] == UInt8(ascii: ",") { i += 1 }
                }
                while b[i] != UInt8(ascii: ")") { i += 1 }
                i += 1
                rows.append(row)
                skipSpace(b, &i)
                guard b[i] == UInt8(ascii: ",") else { break }
                i += 1
                skipSpace(b, &i)
            }
            out[table, default: []] += rows
        }
    }

    private static func find(_ needle: [UInt8], in b: [UInt8], from: Int) -> Int? {
        guard let first = needle.first, b.count >= needle.count else { return nil }
        var i = from
        let last = b.count - needle.count
        while i <= last {
            if b[i] == first {
                var j = 1
                while j < needle.count, b[i + j] == needle[j] { j += 1 }
                if j == needle.count { return i }
            }
            i += 1
        }
        return nil
    }

    private static func skipSpace(_ b: [UInt8], _ i: inout Int) {
        while i < b.count, b[i] == 32 || b[i] == 10 || b[i] == 13 || b[i] == 9 { i += 1 }
    }

    private static func starts(_ word: String, _ b: [UInt8], _ i: Int) -> Bool {
        let w = Array(word.utf8)
        return i + w.count <= b.count && Array(b[i..<i + w.count]) == w
    }

    private static func value(_ b: [UInt8], _ i: inout Int) -> JSONValue {
        if b[i] == quote {
            let s = quoted(b, &i)
            if starts("::jsonb", b, i) {
                i += 7
                return (try? JSONDecoder().decode(JSONValue.self, from: Data(s.utf8))) ?? .null
            }
            return .string(s)
        }
        if starts("null", b, i) { i += 4; return .null }
        if starts("true", b, i) { i += 4; return .bool(true) }
        if starts("false", b, i) { i += 5; return .bool(false) }
        if starts("array[", b, i) {
            i += 6
            var items: [JSONValue] = []
            while true {
                skipSpace(b, &i)
                if b[i] == UInt8(ascii: "]") { i += 1; break }
                items.append(value(b, &i))
                skipSpace(b, &i)
                if b[i] == UInt8(ascii: ",") { i += 1 }
            }
            // ::text[] or ::int[]
            if starts("::", b, i) {
                i += 2
                while i < b.count, b[i] != UInt8(ascii: ","), b[i] != UInt8(ascii: ")") { i += 1 }
            }
            return .array(items)
        }
        let start = i
        while i < b.count, b[i] != UInt8(ascii: ","), b[i] != UInt8(ascii: ")"), b[i] != UInt8(ascii: "]"), b[i] != 32 { i += 1 }
        return Double(String(decoding: b[start..<i], as: UTF8.self)).map(JSONValue.number) ?? .null
    }

    /// A '...' string, where '' stands for one quote.
    private static func quoted(_ b: [UInt8], _ i: inout Int) -> String {
        i += 1
        let start = i
        var escaped = false
        while true {
            if b[i] == quote {
                if i + 1 < b.count, b[i + 1] == quote { escaped = true; i += 2; continue }
                break
            }
            i += 1
        }
        let s = String(decoding: b[start..<i], as: UTF8.self)
        i += 1
        return escaped ? s.replacingOccurrences(of: "''", with: "'") : s
    }
}

#else

enum DevPreview {
    static let available = false
    static var active: Bool { false }
}

struct DevPreviewButton: View {
    var body: some View { EmptyView() }
}

struct DevPreviewSection: View {
    var body: some View { EmptyView() }
}

#endif
