import ArgumentParser
import Foundation
import GrafttyKit

/// Claude Code's status line command when Graftty shows weekly usage. It
/// records the rate limits Claude Code passes on stdin for the app to show,
/// then prints a status line: the output of the user's own command given
/// with `--then`, fed the same stdin, or the weekly figure.
struct ClaudeStatusLine: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "claude-statusline",
        abstract: "Record Claude Code's plan usage from its status line input."
    )

    @Option(name: .long, help: "The user's own status line command, run with the same input")
    var then: String?

    func run() throws {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let now = Date()
        let snapshot = ClaudeUsageSnapshot.parse(statusLineInput: input, now: now)
        // A status line must keep working even if recording fails.
        try? snapshot?.save()
        if let then {
            print(Self.runChained(then, input: input), terminator: "")
        } else if let label = snapshot?.headerLabel(now: now) {
            print(label)
        }
    }

    static func runChained(_ command: String, input: Data) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        let stdin = Pipe()
        let stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        do {
            try process.run()
        } catch {
            return ""
        }
        try? stdin.fileHandleForWriting.write(contentsOf: input)
        try? stdin.fileHandleForWriting.close()
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: output, as: UTF8.self)
    }
}
