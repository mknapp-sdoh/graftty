import SwiftUI
import GrafttyKit

/// The week's Claude plan usage at the header's trailing end, as Claude
/// Code last reported it to Graftty's status line recorder. Shown only
/// when the user opts in; the reading's age appears once no running
/// session refreshes it.
struct ClaudeUsageHeaderLabel: View {
    let theme: GhosttyTheme
    @AppStorage(SettingsKeys.showClaudeWeeklyUsage) private var isEnabled = false
    @State private var snapshot: ClaudeUsageSnapshot?
    @State private var now = Date()

    var body: some View {
        Group {
            if isEnabled, let label = snapshot?.headerLabel(now: now) {
                Text(label)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundColor(theme.foreground.opacity(0.7))
                    .lineLimit(1)
                    .fixedSize()
                    .help(sessionHelp ?? "Claude plan usage this week")
                    .accessibilityLabel("Claude weekly usage")
                    .accessibilityValue(label)
            }
        }
        .task(id: isEnabled) {
            guard isEnabled else { return }
            while !Task.isCancelled {
                snapshot = await OffMainIO.run { ClaudeUsageSnapshot.load() }
                now = Date()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private var sessionHelp: String? {
        guard let session = snapshot?.session else { return nil }
        return "Claude plan usage this week. Current 5-hour session: \(Int(session.usedPercentage.rounded()))% used."
    }
}
