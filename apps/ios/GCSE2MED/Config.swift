import Foundation

/// Settings baked into the build from `Secrets.xcconfig` (see Secrets.example.xcconfig).
/// The app talks to the same Supabase project as gcse2med.com, so one account works in both.
enum AppConfig {
    private static func value(_ key: String) -> String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // An unset build setting arrives empty, or as the literal "$(NAME)".
        if trimmed.isEmpty || trimmed.hasPrefix("$(") { return nil }
        return trimmed
    }

    private static func url(host: String?) -> URL? {
        guard var host else { return nil }
        if !host.hasPrefix("http") { host = "https://" + host }
        return URL(string: host.hasSuffix("/") ? String(host.dropLast()) : host)
    }

    static let supabaseURL: URL? = url(host: value("GCSE2MEDSupabaseHost"))
    static let supabaseKey: String? = value("GCSE2MEDSupabaseKey")
    static let siteURL: URL = url(host: value("GCSE2MEDSiteHost")) ?? URL(string: "https://gcse2med.com")!

    static var configured: Bool { supabaseURL != nil && supabaseKey != nil }

    /// A page on the website, e.g. site("/privacy").
    static func site(_ path: String) -> URL {
        URL(string: siteURL.absoluteString + (path.hasPrefix("/") ? path : "/" + path)) ?? siteURL
    }
}
