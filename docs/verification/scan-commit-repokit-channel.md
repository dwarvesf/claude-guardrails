# scan-commit: the public checksums of a Repokit channel file pass the 64-hex rule

A commit of `repokit/channel.txt` was blocked. The file is a public list of releases, and each line holds SHA-256 checksums of public programs. For the 64-hex pattern only, the values of `darwin_arm64`, `darwin_amd64`, `linux_amd64`, `linux_arm64` and `before` are now masked, in a file `channel.txt` directly in a folder `repokit`, on a line that has the whole form Repokit writes. Every other pattern still reads the line.

Limit: a real 64-hex secret written as one of those five values, on a line of the whole form, passes.

## Runs (macOS, 2026-12-27)

| Check | Command | Result | Verdict |
|---|---|---|---|
| All scenarios | `bash tests/ci-test.sh <scenario>`, 17 runs | 454 passed, 0 failed | PASS |
| Red: previous hook | `scan-commit-cargo-lock` | 8 failures, all channel pass cases | PASS |
| The real public file, staged in a scratch repo | new hook, then previous hook | exit 0, then exit 2 | PASS |
| 800 KB line that almost has the form | same scenario | 284 ms | PASS |
| Lint | `shellcheck --severity=warning` on the hook | 6 warnings, same count as `main` | PASS |

The same rule is in the git hook of tieubao/dotfiles. Seven deliberate breaks of the rule (any file, any folder, any line, any key, no line start, no line end, mark not stripped) each fail its test, which has the same cases.

Rollback: revert, tag again, and set `REF` in dotfiles to that tag.

Recorded run:

```
Command: bash tests/ci-test.sh scan-commit-cargo-lock
Exit: 0
Verdict: PASS
Output:
Results: 219 passed, 0 failed
```
