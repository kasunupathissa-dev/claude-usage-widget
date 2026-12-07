import Foundation

/// One usage window (the 5-hour session limit or the 7-day weekly limit).
struct UsageWindow: Codable, Hashable {
    var usedPercentage: Double
    var resetsAt: Date?

    enum CodingKeys: String, CodingKey {
        case usedPercentage = "used_percentage"
        case resetsAt = "resets_at"
    }

    init(usedPercentage: Double, resetsAt: Date?) {
        self.usedPercentage = usedPercentage
        self.resetsAt = resetsAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        usedPercentage = try c.decode(Double.self, forKey: .usedPercentage)
        if let epoch = try c.decodeIfPresent(Double.self, forKey: .resetsAt), epoch > 0 {
            resetsAt = Date(timeIntervalSince1970: epoch)
        } else {
            resetsAt = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(usedPercentage, forKey: .usedPercentage)
        try c.encodeIfPresent(resetsAt?.timeIntervalSince1970, forKey: .resetsAt)
    }

    /// Percentage to show at `date`: once the window has reset it is back to 0.
    func percent(at date: Date) -> Double {
        if let resetsAt, resetsAt <= date { return 0 }
        return min(100, max(0, usedPercentage))
    }

    func hasReset(at date: Date) -> Bool {
        guard let resetsAt else { return false }
        return resetsAt <= date
    }
}

/// The JSON written by the Claude Code status line bridge (bridge/claude-usage-statusline.ps1).
struct UsageSnapshot: Codable, Hashable {
    var updatedAt: Date
    var fiveHour: UsageWindow?
    var sevenDay: UsageWindow?

    enum CodingKeys: String, CodingKey {
        case updatedAt = "updated_at"
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
    }

    init(updatedAt: Date, fiveHour: UsageWindow?, sevenDay: UsageWindow?) {
        self.updatedAt = updatedAt
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let epoch = try c.decodeIfPresent(Double.self, forKey: .updatedAt) ?? 0
        updatedAt = Date(timeIntervalSince1970: epoch)
        fiveHour = try c.decodeIfPresent(UsageWindow.self, forKey: .fiveHour)
        sevenDay = try c.decodeIfPresent(UsageWindow.self, forKey: .sevenDay)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(updatedAt.timeIntervalSince1970, forKey: .updatedAt)
        try c.encodeIfPresent(fiveHour, forKey: .fiveHour)
        try c.encodeIfPresent(sevenDay, forKey: .sevenDay)
    }

    static let preview = UsageSnapshot(
        updatedAt: Date().addingTimeInterval(-240),
        fiveHour: UsageWindow(usedPercentage: 38, resetsAt: Date().addingTimeInterval(2 * 3600 + 900)),
        sevenDay: UsageWindow(usedPercentage: 61, resetsAt: Date().addingTimeInterval(3 * 86400 + 5 * 3600))
    )
}

enum UsageFetchError: LocalizedError {
    case badURL
    case http(Int)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .badURL: return "That doesn't look like a URL."
        case .http(let code): return "The server answered HTTP \(code)."
        case .unreadable: return "The response isn't Claude usage data."
        }
    }
}

enum UsageClient {
    /// Fetches the snapshot. Accepts either a GitHub Gist API URL
    /// (https://api.github.com/gists/<id>, printed by setup-iphone-sync.ps1)
    /// or any URL that returns the usage JSON directly.
    static func fetch(from urlString: String) async throws -> UsageSnapshot {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.hasPrefix("http") == true else { throw UsageFetchError.badURL }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json, application/json", forHTTPHeaderField: "Accept")
        request.setValue("claude-usage-widget", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UsageFetchError.http(http.statusCode)
        }
        return try decode(data)
    }

    static func decode(_ data: Data) throws -> UsageSnapshot {
        let decoder = JSONDecoder()
        // GitHub Gist API wraps the file: { "files": { "claude-usage.json": { "content": "..." } } }
        if let gist = try? decoder.decode(GistResponse.self, from: data),
           let file = gist.files["claude-usage.json"] ?? gist.files.values.first,
           let content = file.content?.data(using: .utf8) {
            return try decoder.decode(UsageSnapshot.self, from: content)
        }
        if let snapshot = try? decoder.decode(UsageSnapshot.self, from: data) { return snapshot }
        throw UsageFetchError.unreadable
    }

    private struct GistResponse: Decodable {
        struct File: Decodable { let content: String? }
        let files: [String: File]
    }
}

enum UsageStyle {
    /// Matches the Windows widget: normal, getting close, nearly out.
    static func level(for percent: Double) -> Level {
        if percent >= 90 { return .critical }
        if percent >= 70 { return .warning }
        return .normal
    }

    enum Level { case normal, warning, critical }
}
