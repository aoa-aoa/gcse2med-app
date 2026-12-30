import Foundation

// What the student told us in onboarding, turned into what the app does.
// "Calculations" means maths-skills flashcards; "long answers" means explain
// and describe cards; and so on. Used by the loading screen, the plan, and
// Today's plan, so the questions we ask always change something.

/// Where a student loses marks, and the practice that fixes it.
enum StudyFocus: String, CaseIterable, Identifiable {
    case forgetting, calculations, long, technique, careless
    var id: String { rawValue }

    var glyph: BrandGlyph {
        switch self {
        case .forgetting: .forgetting
        case .calculations: .calculations
        case .long: .longAnswers
        case .technique: .technique
        case .careless: .careless
        }
    }

    var title: String {
        switch self {
        case .forgetting: "Forgetting content"
        case .calculations: "Calculations"
        case .long: "Long answers"
        case .technique: "Exam technique"
        case .careless: "Careless slips"
        }
    }

    /// The practice we give for it, as it appears in the plan.
    var fix: String {
        switch self {
        case .forgetting: "Brain dumps"
        case .calculations: "Calculation cards"
        case .long: "Explain and describe cards"
        case .technique: "Harder exam questions"
        case .careless: "Accuracy rounds"
        }
    }

    /// What we count, after a number: "214 calculation cards".
    var unit: String {
        switch self {
        case .forgetting: "brain dumps"
        case .calculations: "calculation cards"
        case .long: "explain and describe cards"
        case .technique: "harder exam questions"
        case .careless: "accuracy questions"
        }
    }

    /// Which flashcards train it (see FlashcardSessionView's filters).
    var cardFilter: String? {
        switch self {
        case .calculations: "ma"
        case .long: "long"
        default: nil
        }
    }

    /// Which question round trains it.
    var questionStyle: QuestionStyle? {
        switch self {
        case .technique: .hard
        case .careless: .accuracy
        default: nil
        }
    }

    /// How many things in the student's own subjects train this.
    @MainActor
    func count(subjects: [SubjectID], profile: Profile?) async -> Int {
        let content = ContentStore.shared
        var n = 0
        for s in subjects {
            if s.hasCards, cardFilter != nil || self == .forgetting {
                if self == .forgetting {
                    n += await content.chapters(s, board: profile?.board(for: s) ?? .aqa).count
                } else if let cards = try? await content.cards(s, profile: profile) {
                    n += cards.filter { self == .calculations ? $0.maths == true : $0.isLongAnswer }.count
                }
            }
            if s.hasQuestions, let style = questionStyle, let questions = try? await content.questions(s, profile: profile) {
                n += questions.filter(style.matches).count
            }
            if s == .maths, self == .calculations, let questions = try? await content.questions(s, profile: profile) { n += questions.count }
        }
        return n
    }
}

/// A round of questions picked for a reason.
enum QuestionStyle: String, Hashable {
    /// The harder exam-style questions.
    case hard
    /// Quick ones where the only way to lose the mark is a slip.
    case accuracy

    func matches(_ q: Question) -> Bool {
        switch self {
        case .hard: q.level == "Hard"
        case .accuracy: q.level != "Hard" && (q.kind == .numeric || q.skill == "Calculation" || q.skill == "Standard techniques")
        }
    }

    var title: String {
        switch self {
        case .hard: "Harder questions"
        case .accuracy: "Accuracy round"
        }
    }
}

extension Flashcard {
    /// Cards that ask for a written explanation, not a one-word answer.
    var isLongAnswer: Bool {
        guard kind == .flip, var text = front else { return false }
        // Skip a label in front, like "(Required practical 1: ...)".
        if text.hasPrefix("("), let end = text.firstIndex(of: ")") { text = String(text[text.index(after: end)...]) }
        text = text.trimmingCharacters(in: .whitespaces).lowercased()
        return ["explain", "describe", "compare", "evaluate", "discuss", "suggest", "outline", "how does", "why does", "why do", "why is"].contains { text.hasPrefix($0) }
    }
}

/// What the date on Today counts down to.
enum ExamTarget: String, CaseIterable {
    case mock, gcse, test

    var title: String {
        switch self {
        case .mock: "My next mock"
        case .gcse: "My GCSEs"
        case .test: "A class test"
        }
    }

    var countdown: String {
        switch self {
        case .mock: "until your next mock"
        case .gcse: "until your first exam"
        case .test: "until your test"
        }
    }

    var glyph: BrandGlyph {
        switch self {
        case .mock: .mocks
        case .gcse: .target
        case .test: .questions
        }
    }
}

extension Profile {
    var focuses: [StudyFocus] {
        (onboarding?["markLoss"]?.arrayValue ?? []).compactMap { $0.stringValue.flatMap(StudyFocus.init(rawValue:)) }
    }
    var aim: String? { onboarding?["aim"]?.stringValue }
    var examTarget: ExamTarget { onboarding?["examTarget"]?.stringValue.flatMap(ExamTarget.init(rawValue:)) ?? .gcse }
    /// 0 (very hard) to 1 (very easy), as set in onboarding.
    func feel(_ subject: SubjectID) -> Double {
        (onboarding?["feel"]?.objectValue?[subject.rawValue]?.doubleValue ?? 50) / 100
    }
    /// "weekly" reminders come on one day; anything else is every day.
    var weeklyReminder: Bool { onboarding?["reminderRepeat"]?.stringValue == "weekly" }
    /// 1 is Sunday, as in Calendar.
    var reminderWeekday: Int { Int(onboarding?["reminderWeekday"]?.doubleValue ?? 1) }
}
