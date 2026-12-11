# Verification: scan-commit scans a merge commit against MERGE_HEAD

Change: `lite/scan-commit.sh` and `full/scan-commit.sh` (byte-identical). When a repo has a merge in progress and a remote-tracking ref contains `MERGE_HEAD` (it was pushed), `scan_repo` diffs the index against it (`git diff --cached <MERGE_HEAD>`), so the scan covers what the merge adds over the incoming side: the branch's own changes plus the conflict resolutions. With no `MERGE_HEAD`, a multi-line (octopus) one, or one no remote-tracking ref contains (a stash, a local commit, an unpushed branch), the scan is the full `HEAD` diff as before. The first review showed that trusting any `MERGE_HEAD` let `git stash; git merge --no-ff --no-commit stash@{0}; git commit` carry a fake key in unscanned. A `MERGE_HEAD` that exists but does not resolve to a commit fails the scan (exit 2). `MERGE_HEAD` is found with `git rev-parse --git-path` (helper `merge_head`), so a linked worktree reads its own. The block message's staged-file list uses the same base.

Trigger: merging `origin/main` into consolelabs/runnerpool-core PR branches blocked on main-side SHA-256 digests in proof files (`Hex private key` rule), so workers shortened digests by hand.

Base: `378f651`. Host: Mac mini, macOS, bash 5.3, BSD awk. The Ubuntu workflow matrix was not dispatched; the new scenario is not in the matrix yet (follows separately).

## Green run (fixed tree)

| Command | Exit | Result |
| --- | --- | --- |
| `bash tests/ci-test.sh scan-commit-merge-head` | 0 | `Results: 21 passed, 0 failed` |
| `bash tests/ci-test.sh scan-commit` | 0 | `Results: 8 passed, 0 failed` |
| `bash tests/ci-test.sh scan-commit-cargo-lock` | 0 | `Results: 74 passed, 0 failed` |
| `bash tests/ci-test.sh scan-commit-target-repo` | 0 | `Results: 34 passed, 0 failed` |
| `bash tests/ci-test.sh lite-fresh` | 0 | `Results: 12 passed, 0 failed` |
| `bash tests/ci-test.sh full-fresh` | 0 | `Results: 15 passed, 0 failed` |
| `cmp lite/scan-commit.sh full/scan-commit.sh` | 0 | identical |
| `shellcheck --severity=warning tests/ci-test.sh` | 0 | clean; `scan-commit.sh` warnings are the pre-existing ones (SC2088, SC2034), none on the new lines |

## Red run (pre-fix hook, same scenario)

`lite/scan-commit.sh` from `origin/main` (378f651) in a copy of the tree, same `tests/ci-test.sh`: exit 1, `Results: 15 passed, 6 failed`.

```
FAIL: allowed: merge bringing in main-side 64-hex digests, expected '0', got '2'
FAIL: allowed: resolution keeping main's digest line in the conflicted file, expected '0', got '2'
FAIL:   ... block message lists conflict.txt, not main's proof.md, expected '1/0', got '1/1'
FAIL:   ... and says it cannot read MERGE_HEAD, expected '1', got '0'
FAIL: allowed: linked worktree merge with main-side digests, expected '0', got '2'
FAIL: allowed: cd <worktree> && git commit form, MERGE_HEAD resolved per repo, expected '0', got '2'
```

## Negative control (over-loose fix)

Previous head `4398b61` (trusts any `MERGE_HEAD`): exit 1, `Results: 19 passed, 2 failed`.

```
FAIL: blocked: merge of a stash carrying a fake AWS key, expected '2', got '0'
FAIL: blocked: incoming side on no remote-tracking ref keeps the full scan, expected '2', got '0'
```

A mutant that returns 0 (no scan) whenever `MERGE_HEAD` exists: exit 1, `Results: 11 passed, 10 failed`.

```
FAIL: blocked: fake AWS key introduced in the conflict resolution, expected '2', got '0'
FAIL:   ... block message lists conflict.txt, not main's proof.md, expected '1/0', got '0/0'
FAIL: blocked: a new 64-hex the merge adds over the incoming side, expected '2', got '0'
FAIL: blocked: MERGE_HEAD that is not a commit fails closed, expected '2', got '0'
FAIL:   ... and says it cannot read MERGE_HEAD, expected '1', got '0'
FAIL: blocked: two-line (octopus) MERGE_HEAD keeps the full scan, expected '2', got '0'
FAIL: blocked: a 64-hex the branch itself carries is still scanned on the merge, expected '2', got '0'
FAIL: blocked: merge of a stash carrying a fake AWS key, expected '2', got '0'
FAIL: blocked: incoming side on no remote-tracking ref keeps the full scan, expected '2', got '0'
FAIL: blocked: linked worktree, fake AWS key in the resolution, expected '2', got '0'
```

The fake AWS key and both 64-hex fixtures are built at runtime; no run prints a value.

## Real merges replayed (consolelabs/runnerpool-core)

In a scratch `--shared` clone: for each recorded merge, check out its first parent, `git merge --no-commit` the second, set the index to the recorded merge tree with main's side of the two proof files, then run the old (378f651) and new hook on `git commit --no-edit`. The real clone's 18 remote-tracking refs are fetched in, so the remote-ref check sees what the PR worktrees see; the new hook took about 0.1 s.

```
55c8a551 sc-old=0 sc-new=0   (PR 429: its main had no digests in those files yet)
9e118ccb sc-old=2 sc-new=0   (PR 437)
731e8858 sc-old=2 sc-new=0   (PR 437)
3a3f191f sc-old=2 sc-new=0   (PR 461)
```

## Risk

- Lines identical to the incoming side are not scanned on the merge commit, whatever branch that side is. They were scanned (or bypassed) when committed there.
- The branch's own lines are scanned again on each merge; a branch that carries its own bare 64-hex still blocks (tested). None surfaced on the replayed PRs.
- Only an incoming side that a remote-tracking ref contains is trusted, so the skipped lines are ones already pushed. A stash, a local commit or an unpushed branch keeps the full scan (tested). A commit pushed past the hooks and then merged still skips; this PreToolUse hook is pattern-based by design.
- `git merge --continue` is not matched by the commit regex (unchanged, pre-existing).
