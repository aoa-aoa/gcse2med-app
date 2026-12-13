import Foundation

// Revision content: flashcards and exam-style questions. Stored in Supabase
// (content_* tables), downloaded once and kept on the phone so practice works
// offline. Card ids match the website exactly, so progress syncs between the two.

struct FlashcardTopic: Codable, Hashable, Identifiable {
    var subject: String
    var board: String
    var key: String
    var title: String
    var section: String
    var spec: String
    var position: Int
    var id: String { "\(subject)-\(board)-\(key)" }
}

struct Flashcard: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case flip, gap, mcq, match }

    var id: String
    var subject: String
    var board: String
    var topic: String
    var kind: Kind
    var tiers: String
    var courses: String
    var highYield: Bool
    var front: String?
    var back: String?
    var gapText: String?
    var answers: [JSONValue]?
    var question: String?
    var options: [String]?
    var correct: Int?
    var why: String?
    var prompt: String?
    var pairs: [[String]]?
    var position: Int

    /// The accepted spellings for each gap.
    var gapAnswers: [[String]] {
        (answers ?? []).map { value in
            if let list = value.arrayValue { return list.compactMap(\.stringValue) }
            return value.stringValue.map { [$0] } ?? []
        }
    }
}

struct QuestionTopic: Codable, Hashable {
    var subject: String
    var topic: String
    var position: Int
}

struct Question: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case mcq, multi, numeric }

    var id: String
    var subject: String
    var topic: String
    var level: String
    var tier: String
    var skill: String
    var kind: Kind
    var question: String
    var options: [String]?
    var answerIndexes: [Int]?
    var answerValue: Double?
    var tolerance: Double
    var unit: String
    var prefix: String
    var answerDisplay: String?
    var fractions: Bool
    var diagram: String?
    var explanation: String
    var separateOnly: Bool
    var position: Int

    var levelOrder: Int { ["Easy": 0, "Medium": 1, "Hard": 2][level] ?? 1 }
}

/// Everything the app needs, as one value that can be saved to disk.
private struct ContentSnapshot: Codable {
    var version: String
    var flashcardTopics: [FlashcardTopic]
    var questionTopics: [QuestionTopic]
    var questions: [Question]
    /// Cards are downloaded per subject and board, when first needed.
    var cards: [String: [Flashcard]]
}

enum ContentError: LocalizedError {
    case offline, empty
    var errorDescription: String? {
        switch self {
        case .offline: "Connect to the internet once to download the flashcards and questions. After that they work offline."
        case .empty: "The flashcards and questions haven't been loaded into Supabase yet. See apps/api/README.md."
        }
    }
}

@MainActor
final class ContentStore {
    static let shared = ContentStore()

    private var snapshot: ContentSnapshot?
    private var loading: Task<ContentSnapshot, Error>?
    private var checkedVersion = false
    private let api = API.shared

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Content", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("content.plist")
    }

    private init() {
        if let data = try? Data(contentsOf: fileURL) {
            snapshot = try? PropertyListDecoder().decode(ContentSnapshot.self, from: data)
        }
    }

    private func save() {
        guard let snapshot else { return }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if let data = try? encoder.encode(snapshot) { try? data.write(to: fileURL, options: .atomic) }
    }

    /// The content, downloading it (or a newer version) if needed.
    private func base() async throws -> ContentSnapshot {
        if let snapshot, checkedVersion { return snapshot }
        if let loading { return try await loading.value }
        let task = Task<ContentSnapshot, Error> { [weak self] in
            guard let self else { throw ContentError.offline }
            let remoteVersion = try? await self.api.rpc("content_version", as: String.self)
            if let snapshot = self.snapshot, remoteVersion == nil || remoteVersion == snapshot.version {
                // Up to date, or offline with a saved copy.
                self.checkedVersion = remoteVersion != nil
                return snapshot
            }
            guard let remoteVersion else { throw ContentError.offline }
            async let ft: [FlashcardTopic] = self.all("content_flashcard_topics", order: "subject,board,position")
            async let qt: [QuestionTopic] = self.all("content_question_topics", order: "subject,position")
            async let qs: [Question] = self.all("content_questions", order: "subject,position")
            let fresh = ContentSnapshot(version: remoteVersion, flashcardTopics: try await ft, questionTopics: try await qt, questions: try await qs, cards: [:])
            if fresh.questions.isEmpty && fresh.flashcardTopics.isEmpty { throw ContentError.empty }
            self.snapshot = fresh
            self.checkedVersion = true
            self.save()
            return fresh
        }
        loading = task
        defer { loading = nil }
        do {
            return try await task.value
        } catch let error as APIError where error.isNetwork {
            throw ContentError.offline
        }
    }

    /// Downloads every row of a table, 1000 at a time (Supabase's page size).
    private func all<T: Decodable>(_ table: String, order: String, filters: [(String, String)] = []) async throws -> [T] {
        var out: [T] = []
        var offset = 0
        while true {
            var q = api.from(table).select("*")
            for (column, value) in filters { q = q.eq(column, value) }
            for column in order.split(separator: ",") { q = q.order(String(column)) }
            let page: [T] = try await q.limit(1000).offset(offset).fetch()
            out += page
            if page.count < 1000 { break }
            offset += 1000
        }
        return out
    }

    // MARK: - Flashcards

    func flashcardTopics(_ subject: SubjectID, board: Board) async throws -> [FlashcardTopic] {
        let all = try await base().flashcardTopics.filter { $0.subject == subject.rawValue }
        let mine = all.filter { $0.board == board.rawValue }
        return mine.isEmpty ? all.filter { $0.board == Board.aqa.rawValue } : mine
    }

    /// Flashcards are stored by key ("rate-extent"); show their title instead.
    func topicTitle(subject: SubjectID, topic: String) -> String {
        snapshot?.flashcardTopics.first { $0.subject == subject.rawValue && $0.key == topic }?.title ?? topic
    }

    /// The cards for this student's board, course (combined or triple) and tier.
    func cards(_ subject: SubjectID, profile: Profile?) async throws -> [Flashcard] {
        var snap = try await base()
        let board = profile?.board ?? .aqa
        let key = "\(subject.rawValue)-\(board.rawValue)"
        if snap.cards[key] == nil {
            let fetched: [Flashcard]
            do {
                fetched = try await all("content_flashcards", order: "position", filters: [("subject", subject.rawValue), ("board", board.rawValue)])
            } catch let error as APIError where error.isNetwork {
                throw ContentError.offline
            }
            snap.cards[key] = fetched
            snapshot = snap
            save()
        }
        let course = profile?.isTriple == true ? "t" : "c"
        let tier = profile?.scienceHigher == false ? "F" : "H"
        return (snap.cards[key] ?? []).filter { $0.courses.contains(course) && $0.tiers.contains(tier) }
    }

    // MARK: - Questions

    func questionTopics(_ subject: SubjectID) async throws -> [String] {
        try await base().questionTopics.filter { $0.subject == subject.rawValue }.map(\.topic)
    }

    func allQuestions(_ subject: SubjectID) async throws -> [Question] {
        try await base().questions.filter { $0.subject == subject.rawValue }
    }

    /// Questions for this student's tier, and separate-science ones only if they do triple.
    func questions(_ subject: SubjectID, profile: Profile?, topic: String? = nil) async throws -> [Question] {
        let higher = subject == .maths ? (profile?.mathsHigher ?? true) : (profile?.scienceHigher ?? true)
        let separate = profile?.isTriple == true
        return try await allQuestions(subject).filter {
            (higher || $0.tier == "Foundation") && (separate || !$0.separateOnly) && (topic == nil || $0.topic == topic)
        }
    }

    func question(id: String) -> Question? { snapshot?.questions.first { $0.id == id } }

    /// Makes sure questions are downloaded (for screens that look them up by id).
    func prepare() async { _ = try? await base() }
}

// MARK: - Marking

enum Marking {
    /// Lowercase, no accents or apostrophes, and only letters, digits and a few symbols.
    static func normalise(_ s: String) -> String {
        let folded = s.lowercased().decomposedStringWithCompatibilityMapping.unicodeScalars.filter { !(0x0300...0x036F).contains($0.value) }
        var out = ""
        for scalar in folded {
            let c = Character(scalar)
            if c == "\u{2019}" || c == "'" { continue }
            if c.isASCII && (c.isLetter || c.isNumber) || ".+-\u{2212}/ ".contains(c) { out.append(c) } else { out.append(" ") }
        }
        return out.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    /// A gap answer is right if it matches any accepted spelling (case and punctuation ignored).
    static func gapCorrect(_ given: String, accepted: [String]) -> Bool {
        let g = normalise(given)
        guard !g.isEmpty else { return false }
        return accepted.contains { a in
            let n = normalise(a)
            return g == n || (n.count > 4 && g.droppingSuffixS == n.droppingSuffixS)
        }
    }

    /// Numeric answers: tolerance, optional units, commas, and fractions like 3/4.
    static func numericCorrect(_ given: String, question q: Question) -> Bool {
        var s = given.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "\u{2212}", with: "-")
        if !q.prefix.isEmpty, let r = s.range(of: q.prefix) { s.replaceSubrange(r, with: "") }
        if !q.unit.isEmpty, let r = s.range(of: "\\s*" + NSRegularExpression.escapedPattern(for: q.unit) + "\\s*$", options: [.regularExpression, .caseInsensitive]) {
            s.replaceSubrange(r, with: "")
        }
        if let r = s.range(of: "[£$%a-zA-Zµ°²³ ]+$", options: .regularExpression) { s.replaceSubrange(r, with: "") }
        s = s.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, let target = q.answerValue else { return false }
        var value: Double?
        if let m = s.range(of: "^(-?\\d+(?:\\.\\d+)?)\\s*/\\s*(\\d+(?:\\.\\d+)?)$", options: .regularExpression), m == s.startIndex..<s.endIndex {
            let parts = s.split(separator: "/").map { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 2, let a = parts[0], let b = parts[1], b != 0 { value = a / b }
        } else {
            value = Double(s)
        }
        guard let value, value.isFinite else { return false }
        let tolerance = max(q.tolerance, 1e-9)
        return abs(value - target) <= tolerance + abs(target) * 1e-9
    }

    static func choiceCorrect(_ q: Question, picked: [Int]) -> Bool {
        let want = (q.answerIndexes ?? []).sorted()
        if q.kind == .multi { return want == picked.sorted() }
        return picked.count == 1 && want.first == picked[0]
    }

    static func answerText(_ q: Question) -> String {
        if q.kind == .numeric {
            let value = q.answerDisplay ?? q.answerValue.map { $0.rounded() == $0 && abs($0) < 1e15 ? String(Int($0)) : String($0) } ?? ""
            return q.prefix + value + (q.unit.isEmpty ? "" : " \(q.unit)")
        }
        return (q.answerIndexes ?? []).compactMap { i in q.options.flatMap { i < $0.count ? $0[i] : nil } }.joined(separator: ", ")
    }
}

private extension String {
    var droppingSuffixS: String { hasSuffix("s") ? String(dropLast()) : self }
}
