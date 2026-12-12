import GrafttyCommandUI
import Testing

struct SidebarDivergenceAttentionTests {
    @Test("@spec DIVERGE-1.8: While a worktree is at least 50 commits behind its default branch, the Mac and iPad sidebar rows shall show the behind count in an attention color and name the number of commits behind the default branch in hover or accessibility text.")
    func farBehindTurnsAttentionColor() {
        #expect(!SidebarDivergenceGutter.isFarBehind(behindDefault: nil))
        #expect(!SidebarDivergenceGutter.isFarBehind(behindDefault: 49))
        #expect(SidebarDivergenceGutter.isFarBehind(behindDefault: 50))
        #expect(SidebarDivergenceGutter.attentionNote(behindDefault: 49, defaultRef: "origin/main", mergeInProgress: false) == nil)
        #expect(SidebarDivergenceGutter.attentionNote(behindDefault: 72, defaultRef: "origin/main", mergeInProgress: false)
            == "72 commits behind origin/main")
    }

    @Test("@spec DIVERGE-1.9: While a worktree has a merge in progress, the Mac and iPad sidebar rows shall lead the divergence indicator with a merge marker in the attention color, even when the worktree has no other divergence, and explain in hover or accessibility text that the merge must be finished or aborted.")
    func mergeInProgressIsMarked() {
        #expect(SidebarDivergenceGutter.mergeToken.contains("merge"))
        let note = SidebarDivergenceGutter.attentionNote(behindDefault: 60, defaultRef: nil, mergeInProgress: true)
        #expect(note == "merge in progress (MERGE_HEAD): finish or abort it; 60 commits behind the default branch")
    }
}
