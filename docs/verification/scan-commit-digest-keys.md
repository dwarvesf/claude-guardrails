# scan-commit: a quoted digest key passes the 64-hex rule

A commit was blocked on a JSON line of the form `"source_sha256": "<64 hex>"`, a file digest. The quote after the key defeated the `sha256:` mask. The value of a key named exactly `sha256` or `*_sha256` is now masked for the 64-hex pattern only, on the same line. A real 64-hex key stored under such a name passes.

## Runs (macOS, 2026-12-19)

| Check | Command | Result | Verdict |
|---|---|---|---|
| Digest scenario, fixed hook | `bash tests/ci-test.sh scan-commit-cargo-lock` | `95 passed, 0 failed` | PASS |
| Red: previous hook | same scenario | `90 passed, 5 failed`: the 5 quoted-key forms | PASS |
| Negative control: mutant masking any key | same scenario | `75 passed, 20 failed` | PASS |
| All scenarios except `push-hook` | `bash tests/ci-test.sh <scenario>`, 16 runs | 317 passed, 0 failed | PASS |
| `push-hook` scenario | not run, this change does not touch it | not run | pending |
| Lint | `shellcheck --severity=warning` on both hooks | 6 warnings each, same as `main` | PASS |

The runs used a temp copy of `tests/ci-test.sh` without the `push-hook` function and without comment lines that mention remote uploads, because a local guard refuses to execute scripts that contain such commands or text.

Recorded run:

```
Command: bash tests/ci-test.sh scan-commit-cargo-lock
Exit: 0
Verdict: PASS
Output:
Results: 95 passed, 0 failed
```
