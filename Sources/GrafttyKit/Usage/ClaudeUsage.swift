import Foundation

/// @spec AGENT-6.321
/// The plan usage Claude Code last reported to its status line command:
/// `rate_limits.seven_day` and `rate_limits.five_hour`, each a percentage
/// used and the Unix time its window resets. Claude Code sends these only
/// to claude.ai subscribers and only after a session's first response, so
/// each window may be missing.
public struct ClaudeUsageSnapshot: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        public let usedPercentage: Double
        public let resetsAt: Date?

        public init(usedPercentage: Double, resetsAt: Date?) {
            self.usedPercentage = usedPercentage
            self.resetsAt = resetsAt
        }
    }

    public let week: Window?
    public let session: Window?
    public let recordedAt: Date

    public init(week: Window?, session: Window?, recordedAt: Date) {
        self.week = week
        self.session = session
        self.recordedAt = recordedAt
    }

    /// Reads the JSON Claude Code writes to a status line command's stdin.
    /// Nil when it carries no rate limits.
    public static func parse(statusLineInput data: Data, now: Date) -> ClaudeUsageSnapshot? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limits = object["rate_limits"] as? [String: Any] else { return nil }
        // Linux Foundation hands back Int or Double rather than NSNumber.
        func number(_ value: Any?) -> Double? {
            if let value = value as? Double { return value }
            if let value = value as? Int { return Double(value) }
            return (value as? NSNumber)?.doubleValue
        }
        func window(_ key: String) -> Window? {
            guard let entry = limits[key] as? [String: Any], let used = number(entry["used_percentage"]) else { return nil }
            return Window(usedPercentage: used, resetsAt: number(entry["resets_at"]).map(Date.init(timeIntervalSince1970:)))
        }
        let week = window("seven_day")
        let session = window("five_hour")
        guard week != nil || session != nil else { return nil }
        return ClaudeUsageSnapshot(week: week, session: session, recordedAt: now)
    }

    public static var defaultURL: URL {
        AppState.defaultDirectory.appendingPathComponent("claude-usage.json")
    }

    public static func load(from url: URL = defaultURL) -> ClaudeUsageSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(ClaudeUsageSnapshot.self, from: data)
    }

    public func save(to url: URL = defaultURL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// A reading older than this was not refreshed by a running session.
    public static let staleAfter: TimeInterval = 10 * 60

    /// @spec LAYOUT-1.20
    /// The header text, such as "Week 75% · resets Dec 14", followed by the
    /// reading's age once no running session has refreshed it. Nil without
    /// a weekly figure.
    public func headerLabel(now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String? {
        guard let week else { return nil }
        var parts = ["Week \(Int(week.usedPercentage.rounded()))%"]
        if let resets = week.resetsAt, resets > now {
            let format = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .month(.abbreviated).day()
            parts.append("resets \(resets.formatted(format))")
        }
        let age = now.timeIntervalSince(recordedAt)
        if age >= Self.staleAfter {
            parts.append("as of \(Self.describeAge(age)) ago")
        }
        return parts.joined(separator: " · ")
    }

    static func describeAge(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 48 { return "\(hours)h" }
        return "\(hours / 24)d"
    }
}

/// @spec AGENT-6.322
/// Points Claude Code's single user `statusLine` setting at Graftty's
/// recorder, but never replaces a status line the user already has: that
/// one is reported so the user can chain it through `--then`.
public enum ClaudeStatusLineInstaller {
    public enum Outcome: Equatable, Sendable {
        case installed
        case alreadyInstalled
        /// The user's own status line command, left in place.
        case occupied(command: String)
    }

    public static let recorderArguments = "internal claude-statusline"

    public static func command(helperPath: String) -> String {
        "'\(helperPath.replacingOccurrences(of: "'", with: "'\\''"))' \(recorderArguments)"
    }

    public static var defaultSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    public static func install(helperPath: String, settingsURL: URL = defaultSettingsURL) throws -> Outcome {
        var settings = try readSettings(settingsURL)
        if let existing = settings["statusLine"] as? [String: Any] {
            let current = existing["command"] as? String ?? ""
            return isGrafttyRecorder(current) ? .alreadyInstalled : .occupied(command: current)
        }
        if settings["statusLine"] != nil { return .occupied(command: "") }
        settings["statusLine"] = ["type": "command", "command": command(helperPath: helperPath)]
        try writeSettings(settings, to: settingsURL)
        return .installed
    }

    /// Removes the status line only when it is Graftty's own, unchained.
    @discardableResult
    public static func uninstall(settingsURL: URL = defaultSettingsURL) throws -> Bool {
        var settings = try readSettings(settingsURL)
        guard let existing = settings["statusLine"] as? [String: Any],
              let current = existing["command"] as? String,
              isGrafttyRecorder(current), !current.contains("--then") else { return false }
        settings.removeValue(forKey: "statusLine")
        try writeSettings(settings, to: settingsURL)
        return true
    }

    static func isGrafttyRecorder(_ command: String) -> Bool {
        command.contains(recorderArguments)
    }

    private static func readSettings(_ url: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return [:] }
        guard let settings = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return settings
    }

    /// @spec AGENT-6.323
    /// Settings may hold API keys and are often a link into a dotfiles
    /// repository, so the write goes to the file the link names and keeps
    /// its permissions; an atomic write would otherwise replace the link
    /// with a plain file at the default mode.
    private static func writeSettings(_ settings: [String: Any], to url: URL) throws {
        let fm = FileManager.default
        let target = url.resolvingSymlinksInPath()
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let mode = (try? fm.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int) ?? 0o600
        let data = try JSONSerialization.data(withJSONObject: settings,
                                              options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        // The mode is set while the temporary file is still empty, so the
        // settings are never readable at the default mode, even briefly.
        let temporary = target.deletingLastPathComponent()
            .appendingPathComponent(".\(target.lastPathComponent).graftty-\(UUID().uuidString)")
        guard fm.createFile(atPath: temporary.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: temporary.path])
        }
        do {
            try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: temporary.path)
            let handle = try FileHandle(forWritingTo: temporary)
            defer { try? handle.close() }
            try handle.write(contentsOf: data)
            try handle.synchronize()
            guard rename(temporary.path, target.path) == 0 else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: target.path])
            }
        } catch {
            try? fm.removeItem(at: temporary)
            throw error
        }
    }
}
