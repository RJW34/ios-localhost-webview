import Foundation

/// Stores the target site URL the user enters on first launch. Kept only on
/// the device (UserDefaults); never compiled into the app.
enum ServerStore {
    private static let key = "targetServerURL"

    static var url: URL? {
        guard let s = UserDefaults.standard.string(forKey: key) else { return nil }
        return normalize(s)
    }

    static var rawString: String {
        UserDefaults.standard.string(forKey: key) ?? ""
    }

    static func save(_ string: String) -> URL? {
        guard let url = normalize(string) else { return nil }
        UserDefaults.standard.set(url.absoluteString, forKey: key)
        return url
    }

    /// Accepts "example.com" or "https://example.com"; defaults to https and
    /// requires a host.
    static func normalize(_ input: String) -> URL? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "https://" + s }
        guard let url = URL(string: s), let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}
