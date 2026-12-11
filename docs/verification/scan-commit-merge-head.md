# Verification: scan-commit scans a merge commit against MERGE_HEAD

Change: `lite/scan-commit.sh` and `full/scan-commit.sh` (byte-identical). When a repo has a merge in progress, `scan_repo` diffs the index against `MERGE_HEAD` (`git diff --cached <MERGE_HEAD>`), so the scan covers what the merge adds over the incoming side: the branch's own changes plus the conflict resolutions. With no `MERGE_HEAD`, or a multi-line (octopus) one, the scan is the full `HEAD` diff as before. A `MERGE_HEAD` that exists but does not resolve to a commit fails the scan (exit 2). `MERGE_HEAD` is found with `git rev-parse --git-path`, so a linked worktree reads its own.

Trigger: merging `origin/main` into consolelabs/runnerpool-core PR branches blocked on main-side SHA-256 digests in proof files (`Hex private key` rule), so workers shortened digests by hand.

Base: `378f651`. Host: Mac mini, macOS, bash 5.3, BSD awk. The Ubuntu workflow matrix was not dispatched; the new scenario is not in the matrix yet (follows separately).

## Green run (fixed tree)

| Command | Exit | Result |
| --- | --- | --- |
| `bash tests/ci-test.sh scan-commit-merge-head` | 0 | `Results: 16 passed, 0 failed` |
| `bash tests/ci-test.sh scan-commit` | 0 | `Results: 8 passed, 0 failed` |
| `bash tests/ci-test.sh scan-commit-cargo-lock` | 0 | `Results: 74 passed, 0 failed` |
| `bash tests/ci-test.sh scan-commit-target-repo` | 0 | `Results: 34 passed, 0 failed` |
| `bash tests/ci-test.sh lite-fresh` | 0 | `Results: 12 passed, 0 failed` |
| `bash tests/ci-test.sh full-fresh` | 0 | `Results: 15 passed, 0 failed` |
| `cmp lite/scan-commit.sh full/scan-commit.sh` | 0 | identical |
| `shellcheck --severity=warning tests/ci-test.sh` | 0 | clean; `scan-commit.sh` warnings are the pre-existing ones (SC2088, SC2034), none on the new lines |

## Red run (pre-fix hook, same scenario)

`lite/scan-commit.sh` from `origin/main` (378f651) in a copy of the tree, same `tests/ci-test.sh`: exit 1, `Results: 11 passed, 5 failed`.

```
FAIL: allowed: merge bringing in main-side 64-hex digests, expected '0', got '2'
FAIL: allowed: resolution keeping main's digest line in the conflicted file, expected '0', got '2'
FAIL:   ... and says it cannot read MERGE_HEAD, expected '1', got '0'
FAIL: allowed: linked worktree merge with main-side digests, expected '0', got '2'
FAIL: allowed: cd <worktree> && git commit form, MERGE_HEAD resolved per repo, expected '0', got '2'
```

## Negative control (over-loose fix)

A mutant that returns 0 (no scan) whenever `MERGE_HEAD` exists: exit 1, `Results: 10 passed, 6 failed`.

```
FAIL: blocked: fake AWS key introduced in the conflict resolution, expected '2', got '0'
FAIL: blocked: a new 64-hex the merge adds over the incoming side, expected '2', got '0'
FAIL: blocked: MERGE_HEAD that is not a commit fails closed, expected '2', got '0'
FAIL:   ... and says it cannot read MERGE_HEAD, expected '1', got '0'
FAIL: blocked: two-line (octopus) MERGE_HEAD keeps the full scan, expected '2', got '0'
FAIL: blocked: linked worktree, fake AWS key in the resolution, expected '2', got '0'
```

The fake AWS key and both 64-hex fixtures are built at runtime; no run prints a value.

## Risk

- Lines identical to the incoming side are not scanned on the merge commit, whatever branch that side is. They were scanned (or bypassed) when committed there.
- Anyone who can write `.git/MERGE_HEAD` can point it at a commit that already holds a secret and skip the scan for those lines. `git commit --no-verify` is an easier skip for the git hook, and this PreToolUse hook is pattern-based by design.
- `git merge --continue` is not matched by the commit regex (unchanged, pre-existing).
