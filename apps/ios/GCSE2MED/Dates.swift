import Foundation

/// Times are always shown in UK time, wherever the phone thinks it is.
enum Dates {
    static let london = TimeZone(identifier: "Europe/London")!

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.timeZone = london
        f.dateFormat = format
        return f
    }

    private static let day = formatter("EEE d MMM")
    private static let longDay = formatter("EEEE d MMMM")
    private static let time = formatter("HH:mm")
    private static let key = formatter("yyyy-MM-dd")
    private static let hour = formatter("H")

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso = ISO8601DateFormatter()
    private static let postgres: DateFormatter = {
        // Postgres sometimes sends "2026-12-13 14:00:00.123456+00".
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZZZZZ"
        return f
    }()

    /// Parses Supabase timestamps (with or without fractional seconds) and plain dates.
    static func parse(_ string: String?) -> Date? {
        guard var s = string, !s.isEmpty else { return nil }
        if let d = isoFractional.date(from: s) ?? iso.date(from: s) { return d }
        // Trim microseconds to milliseconds, which ISO8601DateFormatter understands.
        if let dot = s.firstIndex(of: "."), let end = s[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let fraction = s[s.index(after: dot)..<end]
            if fraction.count > 3 { s.replaceSubrange(s.index(after: dot)..<end, with: fraction.prefix(3)) }
            if let d = isoFractional.date(from: s.replacingOccurrences(of: " ", with: "T")) { return d }
        }
        if let d = postgres.date(from: s) { return d }
        if s.count == 10 { return key.date(from: s) }
        return nil
    }

    static func iso(_ date: Date = Date()) -> String { isoFractional.string(from: date) }

    static func formatDay(_ s: String) -> String { parse(s).map(day.string(from:)) ?? "" }
    static func formatLongDay(_ s: String) -> String { parse(s).map(longDay.string(from:)) ?? "" }
    static func formatTime(_ s: String) -> String { parse(s).map(time.string(from:)) ?? "" }
    static func dayKey(_ date: Date) -> String { key.string(from: date) }

    static func relativeDay(_ s: String) -> String {
        guard let d = parse(s) else { return "" }
        let k = dayKey(d)
        if k == dayKey(Date()) { return "Today" }
        if k == dayKey(Date().addingTimeInterval(86_400)) { return "Tomorrow" }
        if k == dayKey(Date().addingTimeInterval(-86_400)) { return "Yesterday" }
        return day.string(from: d)
    }

    static func fromNow(_ s: String) -> String {
        guard let d = parse(s) else { return "" }
        let diff = d.timeIntervalSinceNow
        let abs = Swift.abs(diff)
        for (seconds, name) in [(86_400.0, "day"), (3_600.0, "hour"), (60.0, "min")] where abs >= seconds {
            let n = Int((abs / seconds).rounded())
            let label = "\(n) \(name)\(n == 1 ? "" : "s")"
            return diff > 0 ? "in \(label)" : "\(label) ago"
        }
        return "now"
    }

    static func daysUntil(_ dateOnly: String) -> Int {
        guard let d = iso.date(from: dateOnly + "T09:00:00Z") else { return 0 }
        return max(0, Int(ceil(d.timeIntervalSinceNow / 86_400)))
    }

    static func greeting() -> String {
        let h = Int(hour.string(from: Date())) ?? 12
        return h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
    }

    static func formatMark(_ mark: Flex?, _ max: Flex?) -> String? {
        guard let mark else { return nil }
        let n: (Double) -> String = { $0.rounded() == $0 ? String(Int($0)) : String(format: "%.1f", $0) }
        guard let max else { return n(mark.value) }
        return "\(n(mark.value)) / \(n(max.value))"
    }
}
