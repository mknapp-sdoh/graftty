import SwiftUI

/// `↑X[+] ↓Y` divergence summary shared by the Mac and mobile worktree rows,
/// as one concatenated `Text` so both tokens share a text run (native
/// baseline/kerning, no HStack gap) while carrying their own colors. The
/// ahead side shows `↑0+` when there are uncommitted changes so the dirty
/// indicator never disappears; the behind side uses a less-muted foreground. Callers decide when
/// stats are empty enough to omit the gutter.
///
/// A worktree far behind its default branch shows the behind side in an
/// attention color, and a merge left in progress leads with a marker.
public struct SidebarDivergenceGutter: View {
    /// @spec DIVERGE-1.8
    /// Commits behind the default branch from which the behind side turns
    /// to the attention color.
    public static let farBehindThreshold = 50
    public static let mergeToken = "⚠︎merge"

    let ahead: Int
    let behind: Int
    let hasUncommittedChanges: Bool
    let aheadColor: Color
    let behindColor: Color
    let behindDefault: Int?
    let mergeInProgress: Bool
    let attentionColor: Color

    public init(ahead: Int, behind: Int, hasUncommittedChanges: Bool, aheadColor: Color, behindColor: Color = .primary.opacity(0.75),
                behindDefault: Int? = nil, mergeInProgress: Bool = false, attentionColor: Color = .orange) {
        self.ahead = ahead
        self.behind = behind
        self.hasUncommittedChanges = hasUncommittedChanges
        self.aheadColor = aheadColor
        self.behindColor = behindColor
        self.behindDefault = behindDefault
        self.mergeInProgress = mergeInProgress
        self.attentionColor = attentionColor
    }

    public static func isFarBehind(behindDefault: Int?) -> Bool {
        (behindDefault ?? 0) >= farBehindThreshold
    }

    /// Hover and accessibility text for what the color and marker mean, or
    /// nil when neither applies.
    public static func attentionNote(behindDefault: Int?, defaultRef: String?, mergeInProgress: Bool) -> String? {
        var notes: [String] = []
        if mergeInProgress { notes.append("merge in progress (MERGE_HEAD): finish or abort it") }
        if let behindDefault, isFarBehind(behindDefault: behindDefault) {
            notes.append("\(behindDefault) commits behind \(defaultRef ?? "the default branch")")
        }
        return notes.isEmpty ? nil : notes.joined(separator: "; ")
    }

    /// Each side's token, or nil when it has nothing to say.
    public static func tokens(ahead: Int, behind: Int, hasUncommittedChanges: Bool) -> (ahead: String?, behind: String?) {
        (ahead > 0 || hasUncommittedChanges ? "↑\(ahead)\(hasUncommittedChanges ? "+" : "")" : nil,
         behind > 0 ? "↓\(behind)" : nil)
    }

    public var body: some View {
        commitsText
            .font(.system(size: 10, design: .monospaced))
    }

    private var commitsText: Text {
        let tokens = Self.tokens(ahead: ahead, behind: behind, hasUncommittedChanges: hasUncommittedChanges)
        let behindTint = Self.isFarBehind(behindDefault: behindDefault) ? attentionColor : behindColor
        let parts = [
            mergeInProgress ? Text(Self.mergeToken).foregroundColor(attentionColor) : nil,
            tokens.ahead.map { Text($0).foregroundColor(aheadColor) },
            tokens.behind.map { Text($0).foregroundColor(behindTint) },
        ].compactMap { $0 }
        guard let first = parts.first else { return Text("") }
        return parts.dropFirst().reduce(first) { $0 + Text(" ") + $1 }
    }
}
