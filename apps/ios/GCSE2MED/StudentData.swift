import Foundation

/// Things a student writes themselves (past papers, spec checklist ticks).
/// Kept on the phone, and saved to the student_data table so they follow the
/// account to a new phone. If the table isn't there yet, the phone copy works
/// on its own. See apps/api/migrations/0004_student_data.sql.
@MainActor
enum StudentData {
    private struct Saved: Codable { var value: String; var updatedAt: String }

    private static var waiting: [String: Task<Void, Never>] = [:]
    private static func slot(_ key: String, _ userID: String) -> String { "g2m-data-\(userID)-\(key)" }

    private static func saved(_ key: String, _ userID: String) -> Saved? {
        guard let data = UserDefaults.standard.data(forKey: slot(key, userID)) else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data)
    }

    private static func store(_ s: Saved, _ key: String, _ userID: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: slot(key, userID))
    }

    private static func decode<T: Decodable>(_ s: Saved?, _ type: T.Type) -> T? {
        guard let s else { return nil }
        return try? JSONDecoder().decode(T.self, from: Data(s.value.utf8))
    }

    /// The copy on this phone.
    static func local<T: Decodable>(_ key: String, as type: T.Type, userID: String) -> T? {
        decode(saved(key, userID), type)
    }

    static func save<T: Encodable>(_ key: String, _ value: T, userID: String) {
        guard let data = try? JSONEncoder().encode(value), let text = String(data: data, encoding: .utf8) else { return }
        let s = Saved(value: text, updatedAt: Dates.iso())
        store(s, key, userID)
        // Ticking a list saves often: send once things settle.
        waiting[key]?.cancel()
        waiting[key] = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            Outbox.shared.send(.init(table: "student_data", op: .upsert, rows: [[
                "user_id": .string(userID), "key": .string(key), "value": .string(s.value), "updated_at": .string(s.updatedAt),
            ]]))
        }
    }

    /// The account's copy, if it is newer than this phone's.
    static func pull<T: Decodable>(_ key: String, as type: T.Type, userID: String) async -> T? {
        let found = try? await API.shared.from("student_data").select("value,updated_at").eq("user_id", userID).eq("key", key).first(Saved.self)
        guard let found, let theirs = Dates.parse(found.updatedAt) else { return nil }
        if let mine = saved(key, userID).flatMap({ Dates.parse($0.updatedAt) }), mine >= theirs.addingTimeInterval(-1) { return nil }
        let s = Saved(value: found.value, updatedAt: found.updatedAt)
        guard let value = decode(s, type) else { return nil }
        store(s, key, userID)
        return value
    }
}

/// Files that ship inside the app (StudyFiles/): summary sheets, the past
/// paper topic lists and the spec checklists.
enum StudyFiles {
    static func url(_ file: String) -> URL? {
        let parts = file.split(separator: ".")
        guard parts.count == 2 else { return nil }
        return Bundle.main.url(forResource: String(parts[0]), withExtension: String(parts[1]), subdirectory: "StudyFiles")
    }

    static func json<T: Decodable>(_ file: String, as type: T.Type) -> T? {
        guard let url = url(file), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
