import Foundation
import Testing
@testable import GrafttyKit
import GrafttyProtocol

@Suite("Behind the default branch and merges in progress")
struct WorktreeBehindDefaultTests {
    private static func stubDiffAndStatus(_ executor: FakeCLIExecutor, diffBase: String) {
        executor.stub(command: "git", args: ["diff", "--shortstat", "--no-ext-diff", "--no-textconv", "\(diffBase)...HEAD", "--"],
                      output: .init(stdout: "", stderr: "", exitCode: 0))
        executor.stub(command: "git", args: expectedWorktreeStatusArguments,
                      output: .init(stdout: "", stderr: "", exitCode: 0))
    }

    @Test("@spec DIVERGE-3.6: When computing divergence, the application shall count the commits on the default ref that HEAD lacks, reusing the behind count when the default ref is the only upstream ref and otherwise running `git rev-list --count <defaultRef> ^HEAD`, so pushes to the branch's own upstream do not count as falling behind the default branch.")
    func behindDefaultExcludesBranchUpstream() async throws {
        let single = FakeCLIExecutor()
        single.stub(command: "git", args: ["rev-list", "--left-right", "--count", "HEAD...origin/main"],
                    output: .init(stdout: "0\t64\n", stderr: "", exitCode: 0))
        Self.stubDiffAndStatus(single, diffBase: "origin/main")
        let alone = try await GitWorktreeStats.compute(
            worktreePath: "/wt", upstreamRefs: UpstreamRefs(defaultRef: "origin/main"), deadline: nil, using: single
        )
        #expect(alone.behindDefault == 64)

        let union = FakeCLIExecutor()
        union.stub(command: "git", args: ["rev-list", "--count", "origin/main", "origin/feature", "^HEAD"],
                   output: .init(stdout: "7\n", stderr: "", exitCode: 0))
        union.stub(command: "git", args: ["rev-list", "--count", "HEAD", "^origin/main", "^origin/feature"],
                   output: .init(stdout: "0\n", stderr: "", exitCode: 0))
        union.stub(command: "git", args: ["rev-list", "--count", "origin/main", "^HEAD"],
                   output: .init(stdout: "4\n", stderr: "", exitCode: 0))
        Self.stubDiffAndStatus(union, diffBase: "origin/feature")
        let both = try await GitWorktreeStats.compute(
            worktreePath: "/wt", upstreamRefs: UpstreamRefs(defaultRef: "origin/main", branchRef: "origin/feature"),
            deadline: nil, using: union
        )
        #expect(both.behind == 7)
        #expect(both.behindDefault == 4)
        #expect(both.toWire().behindDefault == 4)
    }

    @Test("@spec DIVERGE-3.7: While MERGE_HEAD exists in a worktree's own Git directory, including a linked worktree's, the application shall report a merge in progress, found without spawning Git, and carry it to paired clients.")
    func mergeHeadIsDetectedInMainAndLinkedWorktrees() async throws {
        let (root, clone, _) = try await makeClonedRepoOffMain()
        defer { try? FileManager.default.removeItem(at: root) }
        let lane = root.appendingPathComponent("lane")
        try #require(try await shellInRepoOffMain("""
            git worktree add -q -b lane \(lane.path) && \
            printf 'MAIN\\nbeta\\ngamma\\n' > file.txt && git commit -qam main
            """, at: clone) == 0)
        try #require(try await shellInRepoOffMain("printf 'LANE\\nbeta\\ngamma\\n' > file.txt && git commit -qam lane", at: lane) == 0)
        #expect(!GitWorktreeStats.hasMergeInProgress(worktreePath: lane.path))

        // A conflicted merge stops with MERGE_HEAD in the lane's gitdir.
        #expect(try await shellInRepoOffMain("git merge -q main", at: lane) != 0)
        #expect(GitWorktreeStats.hasMergeInProgress(worktreePath: lane.path))
        #expect(!GitWorktreeStats.hasMergeInProgress(worktreePath: clone.path))
        let stats = WorktreeStats(ahead: 0, behind: 0, insertions: 0, deletions: 0, mergeInProgress: true)
        #expect(!stats.isEmpty)
        #expect(stats.toWire().mergeInProgress == true)
        #expect(!stats.toWire().isEmpty)

        try #require(try await shellInRepoOffMain("git merge --abort", at: lane) == 0)
        #expect(!GitWorktreeStats.hasMergeInProgress(worktreePath: lane.path))
    }
}
