import Foundation

// Shapes of the shared Supabase tables (the same tables the website uses).

enum SubjectID: String, Codable, CaseIterable, Hashable, Identifiable {
    case maths, biology, chemistry, physics, english
    var id: String { rawValue }

    var name: String {
        switch self {
        case .biology: "Biology"
        case .chemistry: "Chemistry"
        case .physics: "Physics"
        case .maths: "Maths"
        case .english: "English"
        }
    }

    /// Subjects with flashcards (the sciences).
    static let cardSubjects: [SubjectID] = [.biology, .chemistry, .physics]
    /// Subjects with exam-style questions.
    static let questionSubjects: [SubjectID] = [.maths, .biology, .chemistry, .physics]

    /// "Biology (Combined)" and "Biology" both find biology.
    static func named(_ name: String) -> SubjectID? { allCases.first { name.hasPrefix($0.name) } }

    var hasCards: Bool { Self.cardSubjects.contains(self) }
    var hasQuestions: Bool { Self.questionSubjects.contains(self) }

    var symbol: String {
        switch self {
        case .chemistry: "flask"
        case .biology: "leaf"
        case .physics: "atom"
        case .maths: "function"
        case .english: "book"
        }
    }
}

enum MistakeType: String, Codable, CaseIterable, Hashable {
    case knowledge, exam, careless
    var name: String {
        switch self {
        case .knowledge: "Didn't know it"
        case .exam: "Exam technique"
        case .careless: "Careless slip"
        }
    }
}

enum Board: String, Codable, CaseIterable {
    case aqa, edexcel, ocr
    var name: String {
        switch self {
        case .aqa: "AQA"
        case .edexcel: "Edexcel"
        case .ocr: "OCR"
        }
    }
}

struct Profile: Codable, Equatable {
    var id: String
    var role: String
    var fullName: String?
    var username: String?
    var yearGroup: Int?
    var examBoard: String?
    var subjects: [String]?
    var scienceRoute: String?
    var mathsTier: String?
    var firstExamDate: String?
    var dailyGoalMinutes: Int?
    var reminderTime: String?
    var onboarding: [String: JSONValue]?
    var onboardedAt: String?

    var isStudent: Bool { role == "student" }
    var subjectIDs: [SubjectID] { (subjects ?? []).compactMap(SubjectID.init(rawValue:)) }
    var board: Board { examBoard.flatMap(Board.init(rawValue:)) ?? .aqa }

    /// Each subject can follow its own board (a private candidate might sit
    /// AQA Biology and Edexcel Chemistry). Stored in the onboarding answers;
    /// falls back to the profile's main board.
    func board(for subject: SubjectID) -> Board {
        if let raw = onboarding?["boards"]?.objectValue?[subject.rawValue]?.stringValue, let b = Board(rawValue: raw) { return b }
        return board
    }

    /// Foundation or Higher for one subject. Sciences share one tier.
    func higher(for subject: SubjectID) -> Bool {
        subject == .maths ? mathsHigher : scienceHigher
    }

    /// The student's first exam as a date (9am on the day, UK time).
    var firstExam: Date? {
        guard let s = firstExamDate, s.count >= 10 else { return nil }
        return Dates.parse(String(s.prefix(10)) + "T09:00:00Z")
    }
    var isTriple: Bool { scienceRoute == "triple" }
    /// Science tier lives in the onboarding answers; Higher unless they chose Foundation.
    var scienceHigher: Bool { onboarding?["scienceTier"]?.stringValue != "F" }
    var mathsHigher: Bool { mathsTier != "foundation" }

    var firstName: String {
        if let first = fullName?.trimmingCharacters(in: .whitespaces).split(separator: " ").first { return String(first) }
        return username ?? "there"
    }

    var initials: String {
        let source = fullName ?? username ?? "?"
        return source.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

struct Tuition: Codable {
    struct TutorRef: Codable { var id: String; var name: String? }
    struct ClassInfo: Codable, Identifiable {
        var id: String
        var name: String
        var subject: SubjectID?
        var level: String?
        var meetingUrl: String?
        var tutors: [TutorRef]
        var directThreadId: String?
        var announcementsThreadId: String?
    }

    var tutored: Bool
    var classes: [ClassInfo]
    var nextLesson: NextLesson?
    var workDue: Flex
    var unreadMessages: Flex

    func tutorFirstNames(classID: String) -> String? {
        let names = classes.first { $0.id == classID }?.tutors.compactMap { $0.name?.split(separator: " ").first.map(String.init) } ?? []
        return names.isEmpty ? nil : names.joined(separator: " & ")
    }

    func tutorNames(classID: String) -> String? {
        let names = classes.first { $0.id == classID }?.tutors.compactMap(\.name) ?? []
        return names.isEmpty ? nil : names.joined(separator: " and ")
    }
}

/// A lesson as the "next lesson" card shows it.
struct NextLesson: Codable, Identifiable {
    var id: String
    var classId: String?
    var startsAt: String
    var endsAt: String
    var title: String?
    var topic: String?
    var meetingUrl: String?
    var className: String?
}

struct ClassName: Codable { var name: String?; var meetingUrl: String? }

struct Lesson: Codable, Identifiable {
    var id: String
    var classId: String
    var startsAt: String
    var endsAt: String
    var title: String?
    var topic: String?
    var meetingUrl: String?
    var status: String?
    var notes: String?
    var classes: ClassName?

    var cancelled: Bool { status == "cancelled" }

    var asNext: NextLesson {
        NextLesson(id: id, classId: classId, startsAt: startsAt, endsAt: endsAt, title: title, topic: topic, meetingUrl: meetingUrl, className: classes?.name ?? "Class")
    }
}

struct StoredFile: Codable, Hashable {
    var path: String
    var name: String
    var size: Int?
    var type: String?

    var json: JSONValue {
        var object: [String: JSONValue] = ["path": .string(path), "name": .string(name)]
        if let size { object["size"] = .number(Double(size)) }
        if let type { object["type"] = .string(type) }
        return .object(object)
    }
}

struct Assignment: Codable, Identifiable {
    var id: String
    var classId: String
    var title: String
    var instructions: String?
    var kind: String?
    var topics: [String]?
    var maxMark: Flex?
    var dueAt: String?
    var createdAt: String?
    var classes: ClassName?

    var kindName: String {
        switch kind {
        case "test": "Test"
        case "past_paper": "Past paper"
        case "classwork": "Classwork"
        default: "Homework"
        }
    }
}

struct Submission: Codable, Identifiable {
    var id: String
    var assignmentId: String
    var status: String
    var note: String?
    var files: [StoredFile]?
    var submittedAt: String?
    var mark: Flex?
    var feedback: String?
    var mistakeTypes: [String]?
    var markedAt: String?

    var marked: Bool { status == "marked" }
}

struct Message: Codable, Identifiable, Equatable {
    var id: String
    var threadId: String
    var senderId: String?
    var body: String
    var attachments: [StoredFile]?
    var createdAt: String
}

struct ChatThread: Codable, Identifiable {
    var id: String
    var classId: String
    var className: String
    var subject: SubjectID?
    var kind: String
    var lastMessageAt: String?
    var lastMessage: String?
    var unread: Flex
    var studentName: String?

    var isAnnouncements: Bool { kind == "announcements" }
}

struct NotificationRow: Codable, Identifiable {
    var id: String
    var kind: String
    var title: String
    var body: String?
    var data: [String: JSONValue]?
    var createdAt: String
    var readAt: String?
}

struct TopicStatus: Codable, Identifiable {
    var subject: SubjectID
    var topic: String
    var attempts: Flex
    var correct: Flex
    var cardsSeen: Flex?
    var flashcardBestPct: Flex?
    var accuracyPct: Flex?
    var status: Status

    var id: String { "\(subject.rawValue)-\(topic)" }

    enum Status: String, Codable {
        case secure, gettingThere = "getting_there", weak, notStarted = "not_started"

        var label: String {
            switch self {
            case .secure: "Secure"
            case .gettingThere: "Getting there"
            case .weak: "Weak spot"
            case .notStarted: "Not started"
            }
        }

        var sortOrder: Int {
            switch self {
            case .weak: 0
            case .gettingThere: 1
            case .notStarted: 2
            case .secure: 3
            }
        }
    }
}

// MARK: - Numbers that may arrive as numbers or strings (bigint, numeric)

/// Postgres `bigint` and `numeric` can come back as a number or a string.
struct Flex: Codable, Hashable, ExpressibleByIntegerLiteral {
    var value: Double

    init(_ value: Double) { self.value = value }
    init(integerLiteral value: Int) { self.value = Double(value) }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let d = try? container.decode(Double.self) { value = d }
        else if let s = try? container.decode(String.self), let d = Double(s) { value = d }
        else if container.decodeNil() { value = 0 }
        else { value = 0 }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }

    var int: Int { Int(value.rounded()) }
}

// MARK: - Untyped JSON (rows to write, jsonb columns)

enum JSONValue: Codable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let d):
            if d.rounded() == d, abs(d) < 1e15 { try c.encode(Int64(d)) } else { try c.encode(d) }
        case .bool(let b): try c.encode(b)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        case .null: try c.encodeNil()
        }
    }

    var stringValue: String? {
        switch self {
        case .string(let s): s
        case .number(let d): d.rounded() == d ? String(Int(d)) : String(d)
        case .bool(let b): String(b)
        default: nil
        }
    }

    var arrayValue: [JSONValue]? { if case .array(let a) = self { a } else { nil } }
    var objectValue: [String: JSONValue]? { if case .object(let o) = self { o } else { nil } }
    var boolValue: Bool? { if case .bool(let b) = self { b } else { nil } }
    var doubleValue: Double? { if case .number(let d) = self { d } else { nil } }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByNilLiteral, ExpressibleByFloatLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(floatLiteral value: Double) { self = .number(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(nilLiteral: ()) { self = .null }
}

extension JSONValue {
    static func from(_ value: String?) -> JSONValue { value.map(JSONValue.string) ?? .null }
    static func from(_ value: Int?) -> JSONValue { value.map { .number(Double($0)) } ?? .null }
    static func from(_ value: Bool?) -> JSONValue { value.map(JSONValue.bool) ?? .null }
    static func from(_ values: [String]) -> JSONValue { .array(values.map(JSONValue.string)) }
}

typealias Row = [String: JSONValue]
