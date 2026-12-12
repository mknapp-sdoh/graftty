import Foundation
import Testing
@testable import GrafttyKit
import GrafttyTestSupport

struct ClaudeUsageTests {
    /// Dec 14 2026 00:00 UTC.
    private static let reset: TimeInterval = 1_797_206_400
    private static let input = Data("""
        {"session_id":"s","model":{"display_name":"Opus"},
         "rate_limits":{"five_hour":{"used_percentage":12.4,"resets_at":1797120000},
                        "seven_day":{"used_percentage":75,"resets_at":\(Int(reset))}}}
        """.utf8)

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test("@spec AGENT-6.321: When Claude Code runs Graftty's status line recorder, the application shall record the seven-day and five-hour rate limits from its input, each with its used percentage and reset time, and record nothing when the input carries no rate limits.")
    func recordsRateLimitsFromStatusLineInput() throws {
        let now = Date(timeIntervalSince1970: 1_797_100_000)
        let snapshot = try #require(ClaudeUsageSnapshot.parse(statusLineInput: Self.input, now: now))
        #expect(snapshot.week == .init(usedPercentage: 75, resetsAt: Date(timeIntervalSince1970: Self.reset)))
        #expect(snapshot.session?.usedPercentage == 12.4)
        #expect(snapshot.recordedAt == now)
        #expect(ClaudeUsageSnapshot.parse(statusLineInput: Data(#"{"session_id":"s"}"#.utf8), now: now) == nil)
        #expect(ClaudeUsageSnapshot.parse(statusLineInput: Data("not json".utf8), now: now) == nil)

        let url = try makeTempDir().appendingPathComponent("claude-usage.json")
        try snapshot.save(to: url)
        #expect(ClaudeUsageSnapshot.load(from: url) == snapshot)
    }

    @Test("@spec LAYOUT-1.20: While the user has opted in to Claude weekly usage and a weekly figure has been recorded, the window header shall show it at its trailing end as `Week <percent>% · resets <month day>`, followed by the reading's age once it is ten minutes old.")
    func headerLabelShowsWeekResetAndAge() throws {
        let recorded = Date(timeIntervalSince1970: 1_797_100_000)
        let snapshot = try #require(ClaudeUsageSnapshot.parse(statusLineInput: Self.input, now: recorded))
        let locale = Locale(identifier: "en_US_POSIX")
        #expect(snapshot.headerLabel(now: recorded.addingTimeInterval(60), calendar: utc, locale: locale)
            == "Week 75% · resets Dec 14")
        #expect(snapshot.headerLabel(now: recorded.addingTimeInterval(2 * 3600), calendar: utc, locale: locale)
            == "Week 75% · resets Dec 14 · as of 2h ago")
        let sessionOnly = ClaudeUsageSnapshot(week: nil, session: .init(usedPercentage: 5, resetsAt: nil), recordedAt: recorded)
        #expect(sessionOnly.headerLabel(now: recorded) == nil)
    }

    @Test("@spec AGENT-6.322: When the user opts in to Claude weekly usage, the application shall set Claude Code's user status line to Graftty's recorder only if no status line is set, leave an existing one unchanged and report it for chaining, and on opting out remove the status line only if it is Graftty's unchained recorder.")
    func installsStatusLineOnlyWhenFree() throws {
        let directory = try makeTempDir()
        let settings = directory.appendingPathComponent("settings.json")
        try Data(#"{"model":"opus"}"#.utf8).write(to: settings)

        #expect(try ClaudeStatusLineInstaller.install(helperPath: "/Applications/Graftty.app/Contents/Helpers/graftty",
                                                      settingsURL: settings) == .installed)
        let written = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any])
        #expect(written["model"] as? String == "opus")
        let statusLine = try #require(written["statusLine"] as? [String: Any])
        #expect(statusLine["type"] as? String == "command")
        #expect(statusLine["command"] as? String
            == "'/Applications/Graftty.app/Contents/Helpers/graftty' internal claude-statusline")
        #expect(try ClaudeStatusLineInstaller.install(helperPath: "/x", settingsURL: settings) == .alreadyInstalled)
        #expect(try ClaudeStatusLineInstaller.uninstall(settingsURL: settings))
        let removed = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any])
        #expect(removed["statusLine"] == nil)
        #expect(removed["model"] as? String == "opus")

        let theirs = Data(#"{"statusLine":{"type":"command","command":"~/bin/line.sh"}}"#.utf8)
        try theirs.write(to: settings)
        #expect(try ClaudeStatusLineInstaller.install(helperPath: "/x", settingsURL: settings) == .occupied(command: "~/bin/line.sh"))
        #expect(try !ClaudeStatusLineInstaller.uninstall(settingsURL: settings))
        #expect(try Data(contentsOf: settings) == theirs)

        let missing = directory.appendingPathComponent("new/settings.json")
        #expect(try ClaudeStatusLineInstaller.install(helperPath: "/x", settingsURL: missing) == .installed)
    }

    @Test("@spec AGENT-6.323: When the application writes Claude Code's user settings file, it shall write through a symbolic link to the file it names, keep that file's permissions, and create a new settings file readable only by its owner.")
    func settingsWriteKeepsLinkAndPermissions() throws {
        let directory = try makeTempDir()
        let fm = FileManager.default
        func mode(_ url: URL) throws -> Int {
            try #require(fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
        }

        // A dotfiles-managed settings file reached through a link.
        let target = directory.appendingPathComponent("dotfiles/claude-settings.json")
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"model":"opus"}"#.utf8).write(to: target)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        let link = directory.appendingPathComponent("settings.json")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)

        #expect(try ClaudeStatusLineInstaller.install(helperPath: "/x", settingsURL: link) == .installed)
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == target.path)
        let written = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: target)) as? [String: Any])
        #expect(written["statusLine"] != nil)
        #expect(try mode(target) == 0o600)

        #expect(try ClaudeStatusLineInstaller.uninstall(settingsURL: link))
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == target.path)
        #expect(try mode(target) == 0o600)

        let fresh = directory.appendingPathComponent("fresh/settings.json")
        #expect(try ClaudeStatusLineInstaller.install(helperPath: "/x", settingsURL: fresh) == .installed)
        #expect(try mode(fresh) == 0o600)
    }
}
