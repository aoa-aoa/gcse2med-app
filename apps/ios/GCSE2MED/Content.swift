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
    // Upgraded cards (Biology and Chemistry)
    var chapter: Int?
    var image: String?
    var imageQuestion: String?
    var imageMode: String?
    var overlays: [CardOverlay]?
    var practical: Bool?
    var maths: Bool?

    /// The accepted spellings for each gap.
    var gapAnswers: [[String]] {
        (answers ?? []).map { value in
            if let list = value.arrayValue { return list.compactMap(\.stringValue) }
            return value.stringValue.map { [$0] } ?? []
        }
    }
}

/// A box or label drawn over a card's diagram, in percent of the picture.
/// "c" covers a label until the answer shows; "t" is a label that always shows.
struct CardOverlay: Codable, Hashable {
    var k: String
    var x: Double
    var y: Double
    var w: Double
    var h: Double?
    var t: String?
}

/// One chapter of a flashcard topic and where it sits in the specification.
struct FlashcardChapter: Codable, Hashable, Identifiable {
    var subject: String
    var board: String
    var topic: String
    var chapter: Int
    var specCode: String
    var title: String
    var sectionCode: String?
    var sectionTitle: String?
    var position: Int
    var id: String { "\(subject)-\(board)-\(topic)-\(chapter)" }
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
    /// Where each chapter sits in the specification (for the spec path).
    var chapters: [FlashcardChapter]?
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
            async let chs: [FlashcardChapter]? = try? self.all("content_flashcard_chapters", order: "subject,board,position")
            let fresh = ContentSnapshot(version: remoteVersion, flashcardTopics: try await ft, questionTopics: try await qt, questions: try await qs, cards: [:], chapters: await chs)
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

    /// The chapters of one subject and board, in spec order.
    func chapters(_ subject: SubjectID, board: Board) async -> [FlashcardChapter] {
        let snap = try? await base()
        return (snap?.chapters ?? []).filter { $0.subject == subject.rawValue && $0.board == board.rawValue }.sorted { $0.position < $1.position }
    }

    /// Combined Science students see Edexcel's Haber process cards with
    /// extracting metals and equilibria, where their course teaches it.
    static func displayTopic(_ card: Flashcard, triple: Bool) -> String {
        if !triple && card.subject == "chemistry" && card.board == "edexcel" && card.topic == "edx-separate-1" { return "edx-extracting-equilibria" }
        return card.topic
    }

    /// The cards for this student's board, course (combined or triple) and tier.
    func cards(_ subject: SubjectID, profile: Profile?) async throws -> [Flashcard] {
        var snap = try await base()
        let board = profile?.board(for: subject) ?? .aqa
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

    /// A gap answer is right if it matches any accepted answer. Forgiving the
    /// way an examiner is: case, punctuation, US spellings, number words,
    /// plurals, a leading "the", units written out, and one small typo in a
    /// longer word (two in a long one). Chemical formulae must match exactly.
    static func gapCorrect(_ given: String, accepted: [String]) -> Bool {
        let g = canon(given)
        guard !g.isEmpty else { return false }
        return accepted.contains { a in
            let n = canon(a)
            if g == n { return true }
            if isFormula(a) { return lettersAndDigits(given) == lettersAndDigits(a) }
            let ga = stripArticle(g), na = stripArticle(n)
            if ga == na { return true }
            if let gv = numberAndUnit(ga), let nv = numberAndUnit(na), abs(gv.value - nv.value) <= 1e-9 * max(abs(gv.value), abs(nv.value), 1), gv.unit.isEmpty || nv.unit.isEmpty || gv.unit == nv.unit {
                return true
            }
            let hasDigits = ga.contains { $0.isNumber } || na.contains { $0.isNumber }
            if !hasDigits {
                if ga.replacingOccurrences(of: " ", with: "") == na.replacingOccurrences(of: " ", with: "") && na.count >= 3 { return true }
                if pluralMatch(ga, na) { return true }
                if !ga.contains(" ") && !na.contains(" ") && na.count >= 5 && ga.count >= 4 && !confusable.contains(ga) {
                    return editDistance(ga, na) <= (na.count >= 9 ? 2 : 1)
                }
            }
            return false
        }
    }

    /// Real words one letter apart that mean different things (alkane, alkene):
    /// typing one of these is never treated as a typo of another.
    private static let confusable: Set<String> = [
        "alkane", "alkene", "ethane", "ethene", "propane", "propene", "butane", "butene", "pentane", "pentene", "hexane", "hexene",
        "methane", "octane", "octene", "decane", "decene", "sulfate", "sulfite", "sulfide", "nitrate", "nitrite", "chloride", "chlorine",
        "bromide", "bromine", "fluoride", "fluorine", "iodide", "iodine", "anode", "anion", "cation", "oxide", "oxides", "ionic", "ionise",
        "mitosis", "meiosis", "haploid", "diploid", "glucose", "sucrose", "maltose", "lactose", "fructose",
    ]

    private static let usToUK: [String: String] = [
        "estrogen": "oestrogen", "color": "colour", "colored": "coloured", "tumor": "tumour", "vapor": "vapour", "behavior": "behaviour",
        "hemoglobin": "haemoglobin", "fetus": "foetus", "esophagus": "oesophagus", "fiber": "fibre", "fibers": "fibres", "fertilizer": "fertiliser",
        "fertilizers": "fertilisers", "fertilization": "fertilisation", "specialized": "specialised", "neutralize": "neutralise", "neutralized": "neutralised",
        "catalyze": "catalyse", "analyze": "analyse", "ionize": "ionise", "sulphur": "sulfur", "sulphate": "sulfate", "sulphuric": "sulfuric",
        "sulphide": "sulfide", "aluminum": "aluminium", "cesium": "caesium", "meter": "metre", "meters": "metres", "liter": "litre", "liters": "litres",
        "center": "centre", "anemia": "anaemia", "leukemia": "leukaemia", "feces": "faeces", "gray": "grey", "aging": "ageing", "mold": "mould",
        "defense": "defence", "organize": "organise", "organized": "organised", "organization": "organisation", "recognize": "recognise",
        "synthesize": "synthesise", "hydrolyze": "hydrolyse", "electrolyze": "electrolyse", "oxidize": "oxidise", "oxidized": "oxidised",
        "polymerize": "polymerise", "polymerization": "polymerisation", "crystallize": "crystallise", "crystallization": "crystallisation",
        "glycogen": "glycogen", "diarrhea": "diarrhoea", "hypoglycemia": "hypoglycaemia", "hyperglycemia": "hyperglycaemia",
    ]
    private static let numberWords: [String: String] = [
        "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9",
        "ten": "10", "eleven": "11", "twelve": "12", "twenty": "20", "thirty": "30", "forty": "40", "fifty": "50", "hundred": "100",
    ]
    private static let unitWords: [String: String] = [
        "second": "s", "seconds": "s", "metre": "m", "metres": "m", "gram": "g", "grams": "g", "kilogram": "kg", "kilograms": "kg",
        "mole": "mol", "moles": "mol", "litre": "l", "litres": "l", "degree": "°", "degrees": "°", "kilojoule": "kj", "kilojoules": "kj",
        "joule": "j", "joules": "j", "minute": "min", "minutes": "min", "hour": "h", "hours": "h", "percent": "%", "per cent": "%",
    ]

    /// Lowercase, subscripts and superscripts as plain digits, one kind of dash,
    /// British spellings, number words as digits.
    static func canon(_ s: String) -> String {
        var t = ""
        for scalar in s.unicodeScalars {
            let v = scalar.value
            if (0x2080...0x2089).contains(v) { t.append(String(v - 0x2080)); continue }
            if v == 0x2070 { t.append("0"); continue }
            if v == 0x00B9 { t.append("1"); continue }
            if v == 0x00B2 { t.append("2"); continue }
            if v == 0x00B3 { t.append("3"); continue }
            if (0x2074...0x2079).contains(v) { t.append(String(v - 0x2070)); continue }
            if v == 0x207A || v == 0x208A { t.append("+"); continue }
            if v == 0x207B || v == 0x208B || v == 0x2212 || v == 0x2013 || v == 0x2014 || v == 0x2010 { t.append("-"); continue }
            if v == 0x00D7 || v == 0x00B7 { t.append("x"); continue }
            if v == 0x2103 { t.append("°c"); continue }
            t.unicodeScalars.append(scalar)
        }
        t = t.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        t = t.replacingOccurrences(of: "\u{2019}", with: "").replacingOccurrences(of: "'", with: "")
        t = t.replacingOccurrences(of: "per cent", with: "%")
        // Punctuation to spaces (keep the symbols answers use).
        var cleaned = ""
        for c in t {
            if c.isLetter || c.isNumber || ".+-/%°^ ".contains(c) { cleaned.append(c) } else { cleaned.append(" ") }
        }
        var words = cleaned.split(separator: " ").map(String.init)
        words = words.map { usToUK[$0] ?? numberWords[$0] ?? $0 }
        var out = words.joined(separator: " ")
        while out.hasSuffix(".") { out.removeLast() }
        out = out.replacingOccurrences(of: " °", with: "°").replacingOccurrences(of: "° c", with: "°c").replacingOccurrences(of: "degrees c", with: "°c")
        out = out.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "  ", with: " ")
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Lowercase, no accents or apostrophes, and only letters, digits and a few symbols.
    static func normalise(_ s: String) -> String { canon(s) }

    private static func stripArticle(_ s: String) -> String {
        for a in ["the ", "a ", "an "] where s.hasPrefix(a) { return String(s.dropFirst(a.count)) }
        return s
    }

    private static func lettersAndDigits(_ s: String) -> String {
        canon(s).filter { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" }.replacingOccurrences(of: " ", with: "")
    }

    /// Chemical formulae and symbols (CO2, Na+, H2O): case matters, so these never get typo allowance.
    static func isFormula(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 14, !t.contains(" ") else { return false }
        let uppers = t.filter { $0.isUppercase }.count
        let hasDigit = t.contains { $0.isNumber || (0x2080...0x2089).contains($0.unicodeScalars.first!.value) }
        let allowed = t.allSatisfy { $0.isLetter || $0.isNumber || "()[]+-⁺⁻₊₋²³₀₁₂₃₄₅₆₇₈₉".contains($0) }
        return allowed && t.first?.isUppercase == true && (uppers >= 2 || hasDigit || t.count <= 2 || t.hasSuffix("+") || t.hasSuffix("-"))
    }

    private static func pluralMatch(_ a: String, _ b: String) -> Bool {
        guard a.count >= 3, b.count >= 3 else { return false }
        if a + "s" == b || b + "s" == a || a + "es" == b || b + "es" == a { return true }
        if a.hasSuffix("y") && String(a.dropLast()) + "ies" == b { return true }
        if b.hasSuffix("y") && String(b.dropLast()) + "ies" == a { return true }
        return false
    }

    /// "25 cm3", "0.5 mol/dm3": the number and the unit, units written out made short.
    private static func numberAndUnit(_ s: String) -> (value: Double, unit: String)? {
        var t = s
        for (word, short) in unitWords { t = t.replacingOccurrences(of: " " + word, with: short) }
        t = t.replacingOccurrences(of: " ", with: "")
        var numberPart = ""
        var idx = t.startIndex
        while idx < t.endIndex, t[idx].isNumber || t[idx] == "." || (idx == t.startIndex && (t[idx] == "-" || t[idx] == "+")) {
            numberPart.append(t[idx])
            idx = t.index(after: idx)
        }
        guard !numberPart.isEmpty, let value = Double(numberPart) else { return nil }
        let unit = String(t[idx...])
        if unit.count > 8 { return nil }
        return (value, unit)
    }

    /// Edit distance, counting two swapped letters as one slip.
    private static func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > 2 { return 9 }
        var d = Array(repeating: Array(repeating: 0, count: y.count + 1), count: x.count + 1)
        for i in 0...x.count { d[i][0] = i }
        for j in 0...y.count { d[0][j] = j }
        if x.isEmpty || y.isEmpty { return max(x.count, y.count) }
        for i in 1...x.count {
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[x.count][y.count]
    }

    /// Marks every gap of a card. Answers that can go in either order
    /// ("___ and ___") count wherever they're typed.
    static func gradeGaps(_ card: Flashcard, values: [String]) -> [Bool] {
        let answers = card.gapAnswers
        let parts = (card.gapText ?? "").components(separatedBy: "___")
        var used = Set<Int>()
        var marks: [Bool] = []
        for (i, value) in values.enumerated() {
            if i < answers.count, !used.contains(i), gapCorrect(value, accepted: answers[i]) {
                used.insert(i)
                marks.append(true)
                continue
            }
            var matched = false
            for j in answers.indices where j != i && !used.contains(j) {
                let lo = min(i, j), hi = max(i, j)
                let between = hi == lo + 1 && hi < parts.count ? parts[hi].trimmingCharacters(in: .whitespaces).lowercased() : "x"
                let joiner = ["", ",", "and", "or", "/", "&", ", and", ";"].contains(between)
                let overlap = !Set(answers[i].map(canon)).isDisjoint(with: Set(answers[j].map(canon)))
                if (joiner || overlap) && gapCorrect(value, accepted: answers[j]) {
                    used.insert(j)
                    matched = true
                    break
                }
            }
            marks.append(matched)
        }
        return marks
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
