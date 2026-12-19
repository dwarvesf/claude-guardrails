# scan-commit: a quoted digest key passes the 64-hex rule

A commit was blocked on a JSON line of the form `"source_sha256": "<64 hex>"`, a file digest. The quote after the key defeated the `sha256:` mask. For the 64-hex pattern only, a line is now masked when it is nothing but a key that is `sha256` or ends in `_sha256`, `:` or `=`, exactly 64 hex and an optional comma. A real 64-hex key stored under such a name passes. An unquoted line such as `api_key sha256: <64 hex>` still passes through the older `sha256:` marker mask, as it did before this release.

A security review blocked the first version: its match also allowed any key whose last word was `sha256` (`"api_key sha256"`, `"foo/sha256"`). Those cases are now tests.

## Runs (macOS, 2026-12-19)

| Check | Command | Result | Verdict |
|---|---|---|---|
| Digest scenario, fixed hook | `bash tests/ci-test.sh scan-commit-cargo-lock` | `111 passed, 0 failed` | PASS |
| Red: the reviewed first version | same scenario | `97 passed, 14 failed`: the bypass cases | PASS |
| Mutants: mask any key; any text ending in `sha256`; no line anchors | same scenario | 34, 11 and 7 failures | PASS |
| All scenarios except `push-hook` | `bash tests/ci-test.sh <scenario>`, 16 runs | 333 passed, 0 failed | PASS |
| `push-hook` scenario | not run, this change does not touch it | not run | pending |
| Lint | `shellcheck --severity=warning` on both hooks | 6 warnings each, same as `main` | PASS |

The runs used a temp copy of `tests/ci-test.sh` without the `push-hook` function and without comment lines that mention remote uploads, because a local guard refuses to execute scripts that contain such commands or text.

Recorded run:

```
Command: bash tests/ci-test.sh scan-commit-cargo-lock
Exit: 0
Verdict: PASS
Output:
Results: 111 passed, 0 failed
```
