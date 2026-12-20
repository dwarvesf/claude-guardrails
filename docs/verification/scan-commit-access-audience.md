# scan-commit: a Cloudflare Access audience tag passes the 64-hex rule

A `git commit` from Claude Code was blocked on a Cloudflare Access audience tag in a wrangler config. The tag is a public identifier. For the 64-hex pattern only, a line is now masked when the file is `wrangler.toml`, `wrangler.json` or `wrangler.jsonc` and the line is nothing but a key that ends in `_AUDIENCE` or is `aud` or `AUD`, `:` or `=`, a quoted 64 hex and an optional comma. A real 64-hex secret stored that way in a wrangler config passes.

The rule matches the one in tieubao/dotfiles PR 1239, with one difference. Here the audience mask runs before the digest rules. In the PR's order, the wrangler mark stops the digest-key rule from matching, so `sha256 = "<hex>"` in `wrangler.toml` blocks.

## Runs (macOS, 2026-12-21)

| Check | Command | Result | Verdict |
|---|---|---|---|
| All scenarios | `bash tests/ci-test.sh <scenario>`, 17 runs | 389 passed, 0 failed | PASS |
| Red: previous hook | `scan-commit-cargo-lock` | 7 failures: the audience pass cases | PASS |
| Red: digest keys under the PR 1239 order | same scenario | 2 failures: the `sha256` wrangler cases | PASS |
| Mutant: exemption for any file | same scenario | 12 failures, all block cases | PASS |
| Mutant: exemption for any key | same scenario | 11 failures | PASS |
| Mutant: mark byte not stripped from added text | same scenario | 1 failure: the forged mark | PASS |
| 1.8 MB key-like line in `wrangler.jsonc` | same scenario, own process group | under 2 s | PASS |
| Lint | `shellcheck --severity=warning` on the hook | 6 warnings, same count as `main` | PASS |

Recorded run:

```
Command: bash tests/ci-test.sh scan-commit-cargo-lock
Exit: 0
Verdict: PASS
Output:
Results: 154 passed, 0 failed
```
