# Changelog

All notable changes to claude-guardrails are documented here. Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased]

## [0.4.7] - 2026-12-27

### Fixed

- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - the public checksums in a Repokit channel file no longer trip the 64-hex rule. For that pattern only, in a file `channel.txt` directly in a folder `repokit`, a line of the exact form Repokit writes: number, time, kind (`start`, `trial`, `stop`, `unsafe`, `go`, `date` or `revoke owner`), the checksums of that kind, `before=<hex>` and one signature. Only the values of `darwin_arm64`, `darwin_amd64`, `linux_amd64`, `linux_arm64` and `before` are exempt. They are checksums of public programs. A 64-hex value elsewhere on that line, any other line in the file, and the same line in another file still block. **Accepted tradeoff:** a real 64-hex secret written as one of those five values, on a line that has the whole form, now passes. `scan-secrets.sh` is unchanged.

### Added

- **`scan-commit-cargo-lock` scenario, 65 more assertions** - 9 lines pass, 55 cases block and 1 long line scans in under 2 s. Against the previous hook the 8 channel pass cases fail.

## [0.4.6] - 2026-12-21

### Fixed

- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - a Cloudflare Access audience tag no longer trips the 64-hex rule in a wrangler config. The tag is a public identifier. For that pattern only, a line is masked when the file's basename is exactly `wrangler.toml`, `wrangler.json` or `wrangler.jsonc` and the line is nothing but a key, `:` or `=`, a quoted 64 hex and an optional comma. The key ends in `_AUDIENCE` or is `aud` or `AUD`, bare or in matching quotes. Any other key, file or line shape still blocks. **Accepted tradeoff:** a real 64-hex secret stored under such a key in a wrangler config now passes. `scan-secrets.sh` is unchanged.

### Added

- **`scan-commit-cargo-lock` scenario, 43 more assertions** - 9 lines pass, 33 block and 1 long wrangler line scans in under 2 s. Against the previous hook the 7 audience pass cases fail.

## [0.4.5] - 2026-12-19

### Fixed

- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - a quoted digest key no longer trips the 64-hex rule. A JSON line such as `"source_sha256": "<64 hex>"` blocked the commit, because the quote after the key defeated the `sha256:` mask. For that pattern only, a line is now masked when it is nothing but a digest key, `:` or `=`, exactly 64 hex and an optional comma. The key is the whole word `sha256` or ends in `_sha256`, bare or in matching quotes. `"api_key sha256"`, `"foo/sha256"`, `sha256_secret`, uppercase keys, a bare 64-hex, a one-line JSON object and any trailing text still block, and every other pattern still scans the whole line. **Accepted tradeoff:** a real 64-hex key stored under `sha256` or `*_sha256` now passes. An unquoted line such as `api_key sha256: <64 hex>` still passes through the older `sha256:` marker mask, as it did before this release. `scan-secrets.sh` is unchanged.

### Added

- **`scan-commit-cargo-lock` scenario, 37 more assertions** - 6 digest-key forms and 2 documented limits pass; 29 other keys, bare runs, extra text, split lines and a key under `source_sha256` block. Against the previous hook the 5 quoted forms fail.

## [0.4.4] - 2026-12-12

### Fixed

- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - a merge commit no longer re-scans what the merge brings in from the incoming side. When a merge is in progress (a conflicted `git merge` finished by `git commit`), each repo's scan diffs the index against `MERGE_HEAD` instead of `HEAD` when a remote-tracking ref contains it (it was pushed), so it covers what the merge adds over the incoming branch: the branch's own changes plus the conflict resolutions. Before, merging `main` into a PR branch staged every 64-hex digest already on main (proof files, build digests) and the 64-hex rule blocked the merge. `MERGE_HEAD` is resolved with `git rev-parse --git-path`, so a linked worktree uses its own. A `MERGE_HEAD` that exists but is not a commit fails the scan (exit 2, `SECRET SCAN FAILED`); a multi-line (octopus) `MERGE_HEAD`, or one no remote-tracking ref contains (a stash, a local commit, an unpushed branch), keeps the full `HEAD` scan, so `git stash; git merge --no-ff --no-commit stash@{0}; git commit` cannot carry a key in unscanned; with no merge in progress nothing changes. The block message's list of staged files uses the same base, so it names the file the merge adds, not main's. **Accepted tradeoffs:** content identical to the incoming side is not scanned on the merge commit (it was scanned when committed there); the branch's own lines are scanned again on each merge, so a branch that carries its own bare 64-hex still blocks.
- **`lite/scan-secrets.sh`, `full/scan-secrets.sh`** - the prompt scanner now allows Orca handover transcript paths matching `/orca-handoff-<hex-id>/<64-hex>.txt` at EOL or followed by whitespace, without relaxing bare 64-hex runs, keyed lines (`$keyed` guard intact), wrong extensions, wrong directory prefixes, nested subpaths, or a second bare 64-hex on the same line. `scan-commit.sh` is unchanged.
- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - a staged `codex-hooks.json` no longer trips the 64-hex rule on its trust pins. That file is a hooks manifest whose values are SHA-256 trust pins of hook scripts, so a repin commit stages 64-hex digests by design. For the 64-hex pattern only, a run is masked when the file's basename is exactly `codex-hooks.json` AND the run sits in the pin shape `'^<64 hex> '` (single quote, caret, run, space, single quote), the way the manifest writes it inside a shell compare. A bare 64-hex value in that file, a run in any other pin-shaped position, and the same line in `notes.json`, `hooks/other.json`, `codex-hooks.json.bak` or `my-codex-hooks.json` still block; every other pattern still scans the file in full.
- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - the commit scanner now also scans the repos a commit command names, and fails closed. Two bypasses are closed. `git -C <repoB> commit` did not match the detection regex, so the hook exited 0 and repoB's staged secrets went unscanned; detection now accepts global `-C <dir>` and `-c <k=v>` options between `git` and `commit` (quoted, mixed-quoted, and backslash-escaped words included; `commit-tree` is still left alone). `cd <repoB> && git commit` matched but scanned only the session cwd repo, so repoB went unscanned. The hook does not try to pick the one repo the commit lands in, because a regex and bash can disagree on that and a crafted command (a decoy `git -C <clean repo> commit` first, `cd -P -- <dir>`, an escaped space) could steer a single-target scan away from the secret. Instead it scans every candidate: the payload cwd (always, never replaced), every argument of every `cd` in the command (resolved both against the preceding `cd`s and raw against the payload cwd), and every `-C` of every `git commit` occurrence (resolved against each of those directories and raw against the payload cwd). Candidates that are git work trees are deduped by `git rev-parse --show-toplevel`, each one's staged diff is scanned, and the commit is blocked if any matches. The block message names each repo that matched, with its patterns and staged files. **Behaviour change (accepted tradeoff):** a secret staged in the session cwd repo now also blocks `cd <other repo> && git commit`; fail closed beats a bypass. If no candidate is a git repo, the hook still exits 0 and lets git error. **Work cap:** a timed-out hook lets the commit through (the installer sets a 10 s timeout for this hook), so a command with more than 32 `cd` commands, `cd` arguments, `git commit` occurrences, `-C`/`-c` options, or candidate directories (the payload cwd not counted) is blocked with exit 2 before any per-repo `git` call. The message says the command names too many directories to scan and suggests running the commit from inside the repo. Without the cap, 300 `cd`s into clean repos took 8.1 s; at the cap the worst case measured is under 2 s. Known limits: `pushd`, variable or command-substitution paths (`cd "$DIR"`, `cd "$(...)"`) are not resolved, so a commit into such a repo is scanned only if the session cwd or another named path is that repo.
- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - an added line whose content starts with `++ ` (shell trace output, for example) shows in the diff as `+++ ...`. The extractor treated it as a file header and never scanned it, so a key on such a line was committed unchecked. A `+++ ` line is now a header only between `diff --git` and the first `@@`; inside a hunk it is scanned.
- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - the 64-hex rule no longer blocks digests in lockfiles and checksum files, matching the dotfiles global pre-commit hook. For that pattern only, the scanner skips files named `uv.lock`, `poetry.lock`, `Pipfile.lock`, `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml`, `yarn.lock`, `bun.lock`, `go.sum`, `Gemfile.lock`, `flake.lock`, `composer.lock`, `Package.resolved`, `SHA256SUMS` or `*.sha256` (by basename), and a 64-hex run right after `sha256:`, `sha256: `, `sha256=`, `sha256-`, `sha256 "` or `sha256 '`. Every other pattern still scans those files and lines: a key in `uv.lock` or on a marked line still blocks, and so does a second, unmarked 64-hex on a marked line. `Cargo.lock` keeps its narrower 0.4.2 rule (only the exact `checksum = "<64 hex>"` line is dropped); the dotfiles hook exempts the whole file from the 64-hex rule. The mask runs in one `sed` pass, not an awk match loop: the loop was quadratic per line, so a 2.2 MB minified JSON line with 30,000 `"sha256:<64 hex>"` entries took 33 s and 1.6 MB of `sha256:a` over 120 s, past the 10 s hook timeout, which lets the commit through unscanned. Both now scan in under 1 s.
- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - a staged file with an invalid UTF-8 byte no longer hides the secrets after it. Under a UTF-8 locale macOS awk aborts on the byte (`towc: multibyte conversion failure`) and BSD sed refuses the line (`illegal byte sequence`). The extractor's output was cut short at that line with no error checked, jq then failed on the missing separator, its empty output read as "no match", and the commit passed (exit 0) with a key on the next line. The hook before the digest exemptions passed it the same way. awk and sed now run under `LC_ALL=C`, and `tr` turns every non-ASCII byte into `?` before jq. The scan now fails closed: a non-zero `git diff`, extractor (pipefail) or jq stage, or extractor output without its separator line, blocks the commit with exit 2 and a `SECRET SCAN FAILED` message naming the repo. A malformed patterns file now blocks too; a missing one still fails open, as before. Same fix as the dotfiles global pre-commit hook.

### Added

- **New `scan-commit-merge-head` CI scenario** (21 assertions) - a merge bringing in main-side digests passes, in a normal repo, a linked worktree and the `cd <worktree> && git commit` form; a resolution keeping main's digest line passes; a fake AWS key in the conflict resolution (its block message lists the conflicted file, not main's), a new 64-hex the merge adds, a 64-hex the branch itself carries, a merged stash carrying a fake AWS key, a main that no remote-tracking ref holds, and the same key or digest in a normal commit block; a non-commit `MERGE_HEAD` fails closed with its message; a two-line `MERGE_HEAD` keeps the full scan. Against the pre-fix hook 6 assertions fail (the merge-pass cases and both message checks); against a hook that trusts any `MERGE_HEAD` the stash and no-remote cases fail; against a hook that skips the scan whenever `MERGE_HEAD` exists 10 fail (every block case). The workflow matrix entry follows separately, as for `scan-secrets-hash-context`; run it with `bash tests/ci-test.sh scan-commit-merge-head`.

- **`scan-secrets-hash-context` scenario, 15 more assertions** - `orca-handoff` transcript paths at EOL, followed by whitespace, and inside a multiline prompt pass (each with an `old_rule_blocks` control); keyed `orca-handoff` lines (`secret=`, `private key`, trailing `key:`), wrong/extra/missing extensions (`.key`, `.txt.bak`, none), wrong prefix (`not-orca-handoff`), nested subpath, and a second bare 64-hex on the same line still block.
- **`scan-commit-cargo-lock` scenario, 22 more assertions** - pin-shaped lines in `hooks/codex-hooks.json` and a root `codex-hooks.json` pass (one pin, two pins on a line, two lines); a bare manifest-shaped 64-hex, a second bare run on a pin line, wrong quotes, no caret, no trailing space, uppercase, and a key in the file block; the pin line in `notes.json`, `hooks/other.json`, `codex-hooks.json.bak`, `my-codex-hooks.json` and under a `codex-hooks.json/` directory blocks; 63 and 65 character runs are not matched by the rule and pass.

- **`scan-commit-cargo-lock` scenario, 5 more assertions** - under a UTF-8 locale, an invalid byte line followed by a key blocks and one followed by clean text passes; an `awk` that exits 1, an `awk` that prints nothing, and an invalid patterns JSON each block. CI: 16 scenarios / 251 assertions in `tests/ci-test.sh`.

- **`scan-commit-cargo-lock` scenario, 32 more assertions** - `++ ` content lines with a key and a 64-hex block; a 64-hex in each exempt file name (plus a nested `uv.lock`) and after each `sha256` marker passes; a key in `uv.lock`, a key or a second 64-hex on a marked line, a bare 64-hex in a normal file, `sha512:` and `uv.lock.bak` still block; the two long-line cases above each finish in under 2 s (the hook runs in its own process group, killed after 10 s). CI: 16 scenarios / 246 assertions in `tests/ci-test.sh`.

- **New `scan-commit-target-repo` CI scenario** (34 assertions) - `git -C` with absolute, relative, quoted, and `-c k="v w"` forms; `cd <repoB> && git commit` with the same command string where only the secret moves (nothing staged: allowed; secret in the cwd repo: blocked, fail closed; secret in repoB: blocked); relative, `~`, quoted-with-space, escaped-space, and last-of-several `cd` targets; the single-target bypass shapes (a decoy `git -C <clean repo> commit` before the real commit, a second `git -C` commit, `cd -P -- <repoB>`); a check that the block message names repoB and not the clean cwd repo; `cd sub && cd ..`; a repo subdirectory; `cd` composed with a relative `-C`; a `git commit` mention inside the message; a plain commit in the cwd (clean allowed, dirty blocked); missing, variable, non-repo, and quoted-text `cd` targets with the cwd still scanned; and the work cap (33 `cd`s to real directories blocked with the cap message, 32 allowed, 33 `git commit` occurrences blocked, 2 `cd`s unchanged both ways). Fixtures are built at runtime. Added to the workflow matrix. CI: 16 scenarios / 214 assertions in `tests/ci-test.sh`.

## [0.4.3] - 2026-11-09

### Fixed

- **`lite/scan-secrets.sh`, `full/scan-secrets.sh`** - the prompt scanner no longer blocks SHA-256 digests pasted from terminal output. The 64-hex rule now judges each prompt line on its own. A 64-hex run (optionally `0x`-prefixed) is allowed when its line has hash context and names no key material. Hash context is any of: shasum output form (`<hex>  <path>` or `<hex> *<path>`), BSD form (`SHA256 (<path>) = <hex>`), a word such as `sha256`, `digest`, `checksum`, `hash`, `commit`, `oid`, `tx`, `txid`, `manifest` within 40 characters before the hex, or a URL path segment like `/tx/<hex>`. Key material is `priv`, `secret`, `seed`, `mnemonic`, `wallet key`, or `key=` / `key:` anywhere on the line. A bare run, a run on a key line, a second run on a line, and a run whose context sits on another line all still block. The shared `patterns/secrets.json` is unchanged, so `scan-commit.sh` keeps the plain rule and still blocks staged digests (except `Cargo.lock` checksums, per 0.4.2). The block message no longer says to rephrase a hash.

### Added

- **New `scan-secrets-hash-context` CI scenario** (37 assertions) - 10 allowed shapes, each with a control showing the shared rule alone matches them (the old behaviour); 14 blocked shapes plus a 65-hex non-run and an unrelated secret beside a digest; and a check that `lite` and `full` ship the same hook outside comments. Fixtures are built at runtime. The scenario is in `tests/ci-test.sh` (15 scenarios / 180 assertions); its workflow matrix entry is a separate change, so run it with `bash tests/ci-test.sh scan-secrets-hash-context`.

## [0.4.2] - 2026-10-28

### Fixed

- **`lite/scan-commit.sh`, `full/scan-commit.sh`** - the commit scanner no longer blocks Rust lockfiles. Every `checksum = "<64 hex>"` line in a `Cargo.lock` is a SHA-256 crate digest, and the 64-hex private-key rule blocked each one. The extractor now tracks the current file from each `+++` header and drops a line only when both hold: the file's basename is exactly `Cargo.lock`, and the line matches `^checksum = "[0-9a-f]{64}"$`. Every other line in `Cargo.lock`, and every line in every other file (`NotCargo.lock`, `config.toml`, a `key = "<hex>"` line inside `Cargo.lock`), is scanned as before. An added content line that imitates a `+++` header cannot switch the exemption on, because headers count only between a `diff --git` line and its first `@@`. Fail-open behavior is unchanged. The prompt scanner (`scan-secrets.sh`) is untouched.

### Added

- **New `scan-commit-cargo-lock` CI scenario** (15 assertions) - exempt case at the root and nested; blocked cases for `config.toml`, `NotCargo.lock`, `Cargo.lock.bak`, a `Cargo.lock/` directory, a `key = "<hex>"` shape, trailing text, leading space, uppercase and mixed-case hex (the exemption is lowercase only), a spoofed header line, and a different secret inside `Cargo.lock`; plus a check that `lite` and `full` ship the same hook. Fixtures are built at runtime. CI: 13 scenarios / 128 assertions -> 14 scenarios / 143 assertions.

## [0.4.1] - 2026-09-08

Every `Read`/`Edit` deny rule shipped so far was inert. Claude Code expects `Edit(~/path)`; the space form `Edit ~/path` parses as a bare tool name, so the harness prints `Permission deny rule "Edit ~/.claude/settings.json" matches no known tool` at session start and the rule blocks nothing. That is 17 of 21 rules in `lite` and 36 of 40 in `full`. The `Bash(...)` rules were always correct and are unaffected.

### Fixed

- **`lite/settings.json`, `full/settings.json`** - every deny rule now uses the parenthesised form. No rule was added or removed; the counts are unchanged.
- **`install.sh`** - the merge drops an existing deny rule when its parenthesised twin is among the rules being installed, so an upgrade rewrites the dead strings instead of stacking a second copy beside them. A rule with no twin in the variant list is the user's own and survives verbatim, in whichever form they wrote it. This also keeps `uninstall.sh` exact-string subtraction correct after an upgrade.

### Added

- **New `legacy-deny-migration` CI scenario** (7 assertions) - seeds a pre-0.4.1 settings file with three space-form shipped rules plus one custom rule, installs `lite`, and asserts the shipped rules were rewritten, no duplicates remain, the custom rule is untouched, and uninstall still subtracts cleanly. CI: 12 scenarios / 121 assertions -> 13 scenarios / 128 assertions.

### Upgrade note

Re-run `bash install.sh <variant>` (or `npx claude-guardrails install`) to rewrite the inert rules. Until you do, the `Read`/`Edit` denies from any earlier release are not enforcing anything.

## [0.4.0] - 2026-06-05

Adds detection for two non-hex wallet private-key formats and hardens the BIP39 corpus. Until now the only crypto-key coverage was the 64-hex rule (which catches EVM keys incidentally) and the wordlist-based mnemonic scanner. Base58-encoded keys slipped through entirely. Both new rules lean on structured prefixes and fixed lengths, so they stay false-positive safe: `xpub` extended public keys, IPFS CIDs, P2PKH addresses, and non-`5/K/L` Base58 strings all pass clean.

### Added

- **`patterns/secrets.json`** - two rules: Bitcoin WIF private key (Base58, leading `5`/`K`/`L`, 51-52 chars) and BIP-32 extended private key (`xprv`/`yprv`/`zprv` + testnet `tprv`/`uprv`/`vprv`, ~111 chars). Both apply everywhere the shared pattern set is used: prompts (`scan-secrets.sh`), commits (`scan-commit.sh`), and the personal-layer command/file checks.
- **New `wallet-key-regex` CI scenario** (9 assertions) - WIF + xprv block; xpub, IPFS CIDv0, P2PKH address, and non-`5KL` Base58 pass. Vectors are built at runtime from a non-hex Base58 filler so no literal key lands in the source.
- **Seven `bip39-scan` CI cases** - 24-word mnemonic and 4-per-line whitespace grid must block; two-sub-12 runs, a long-token break, and underscore-joined words must pass; the numbered-list mnemonic limitation is pinned as a documented pass; and a 10k-word ReDoS timing guard. CI: 11 scenarios / 105 assertions -> 12 scenarios / 121 assertions.

### Notes

- **Numbered-list mnemonics** (`1. word 2. word ...`) are a known, documented gap: digit+dot enumerators break the whitespace run. A future enumerator-stripping pass would close it but adds false-positive surface, so it is deferred.
- **Solana / raw Base58 keys** are intentionally out of scope: no structural prefix means no false-positive-safe regex.

### Upgrade note

Re-run `bash install.sh <variant>` (or `npx claude-guardrails install`) to pick up the new `patterns/secrets.json`.

## [0.3.8] - 2026-04-17

Hotfix for v0.3.7. The wordlist-based BIP39 detector shipped in #9 replaced one false-positive regime with another: it tokenised prompts with `scan("\b[a-z]{3,8}\b")`, flattening punctuation out before counting runs, so any prose with 12+ BIP39 vocabulary words in a row got blocked. BIP39 wordlists include common English words (what, else, you, need, feel, that, ready, then, okay, ...), so a single user-reported sentence, "question. What else do you need? If you feel that's ready, then that's ready, okay.", tokenised to 13 wordlist hits and tripped the threshold.

### Fixed

- **`scan-secrets.sh` (both variants)** - the BIP39 pass now only flags runs of 12+ candidate tokens (3-8 lowercase letters) that are separated **solely by whitespace**, then confirms every token in the run is a wordlist member. Real mnemonics are space-separated in every wallet, so they still match; prose is broken up by punctuation, contractions, digits, or short words and no longer accumulates a run. Verified against the exact prompt the user reported: it now passes. Reported by @nntruonghan (#10).

### Added

- **Two `bip39-scan` CI cases** - 12 wordlist words joined by `", "` must pass (was the failing case), newline-wrapped 12-word mnemonic must still block. CI: 11 scenarios / 103 assertions -> 11 scenarios / 105 assertions.

### Upgrade note

Re-run `bash install.sh <variant>` (or `npx claude-guardrails install`) to pick up the new `scan-secrets.sh`. If you hit a BIP39 block on ordinary prose under v0.3.7, upgrading to v0.3.8 resolves it.

## [0.3.7] - 2026-04-17

Replaces the BIP39 mnemonic detector. The previous pattern was `(?i)(^|\s)([a-z]{3,8}\s+){11}[a-z]{3,8}(\s|$)` — "12 or more consecutive lowercase words of 3-8 characters." Ordinary English prose hits that pattern routinely (30-plus short-word runs are common in natural writing), so scan-secrets.sh was blocking legitimate prompts. The regex was never a real BIP39 check; it was a short-word run detector with the wrong name.

### Fixed

- **Wordlist-based BIP39 detection** - `scan-secrets.sh` now loads the official 2048-word BIP39 English wordlist and blocks only when the prompt contains 12+ consecutive tokens all drawn from the list. BIP39 deliberately excludes common English stop-words ("the", "and", "for", "you", ...), so natural prose has near-zero probability of producing a false positive. Verified against the exact prose that previously tripped the regex: it now passes.
- **Removed the broken regex** from `patterns/secrets.json`. The remaining rules (AWS, GitHub, Anthropic, OpenAI, Google, Slack, Stripe, 1Password, PEM, 64-hex, `API_KEY=value`) are unchanged. The labeled-secret rule already catches `mnemonic: ...` / `seed_phrase: ...` assignments, so labeled mnemonic leaks are still covered.
- **Scoping:** the wordlist check runs in `scan-secrets.sh` (prompt scanner) only, not in `scan-commit.sh`. Running it on committed code hit too many false positives on legitimate content (documentation, test fixtures, the wordlist file itself). Commit-time leaks via labeled assignments are still caught by the labeled-secret regex.

### Added

- **`patterns/bip39-english.txt`** - the 2048-word list fetched from `bitcoin/bips`. Installed to `~/.claude/hooks/patterns/bip39-english.txt` alongside `secrets.json`. Override path with `$CLAUDE_GUARDRAILS_BIP39_WORDLIST` for tests.
- **`bip39-scan` CI scenario** - 7 assertions covering: prose with many short words allowed, real 12-word mnemonic blocked, 11-word near-miss allowed, missing wordlist fails open, AWS key still blocked alongside the BIP39 pass, plus install sanity on hook + wordlist files. Wired into the GitHub Actions matrix. CI: 10 scenarios / 96 assertions -> 11 scenarios / 103 assertions.

### Upgrade note

Re-run `bash install.sh <variant>` (or `npx claude-guardrails install`) to pick up the new `scan-secrets.sh`, `scan-commit.sh`, and `patterns/bip39-english.txt`. The merge is additive and preserves custom deny rules and hooks. Until you re-run the installer, the old inline-regex scanner keeps producing false positives on ordinary prose.

## [0.3.6] — 2026-04-17

Follow-up to v0.3.5. The previous release fixed the `$schema` bug for anyone re-running the installer (the jq merge always prefers the new file's value), but the fix happened silently — a user who ran v0.3.6 install after months on a broken v0.3.0–v0.3.4 install had no way to know their guardrails had been inactive the whole time. This release surfaces that state so users understand the remediation.

### Added
- **Install-time remediation notice** — when `install.sh` detects the pre-v0.3.5 `$schema` URL in an existing `~/.claude/settings.json`, it prints a clearly-bordered `NOTICE` after the merge explaining (1) what the old value was, (2) that it silently disabled every guardrail in prior installs, (3) that it's been corrected, and (4) a pointer to the advisory in #6. Fresh installs and existing installs with the correct `$schema` stay quiet (no false positive).
- **`schema-remediation` CI scenario** — 4 assertions covering: broken schema triggers the notice; post-install `$schema` is corrected; fresh install is quiet; correct-existing install is quiet. Wired into the GitHub Actions matrix. CI: 9 scenarios / 92 assertions → 10 scenarios / 96 assertions.

## [0.3.5] — 2026-04-17

Critical hotfix. The wrong `$schema` URL shipped in every release from v0.3.0 through v0.3.4 caused Claude Code to silently discard the entire settings.json. Anyone who installed claude-guardrails fresh on a machine during that window got zero active guardrails — no deny rules, no hooks, no scanner. Reported and fixed by [@valtumi](https://github.com/valtumi) in #3.

### Fixed
- **`$schema` URL in both `lite/settings.json` and `full/settings.json`** — was `https://claude.ai/schemas/claude-code-settings.json` (not accepted by Claude Code), now `https://json.schemastore.org/claude-code-settings.json`. Credit: @valtumi (#3).

### Added
- **CI assertion on `$schema`** — `test_lite_fresh`, `test_full_fresh`, and `test_merge_existing` now verify the post-install `$schema` field matches the schemastore URL. This class of bug previously escaped CI because JSON-parseability and install/uninstall logic tests don't probe whether Claude Code actually honors the file. CI suite: 9 scenarios / 89 assertions → 9 scenarios / 92 assertions.

### Upgrade note
If you have a pre-0.3.5 install, re-running `npx claude-guardrails install` merges the corrected `$schema` value into your existing `~/.claude/settings.json` (the jq merge prefers the new file's value). Or manually edit the `$schema` field to `https://json.schemastore.org/claude-code-settings.json`. **Until you do one of these, your guardrails are not active.**

## [0.3.4] — 2026-04-17

Adds a commit-time secret scanner, closing the gap between the prompt-submit scanner (which catches pasted credentials) and the code Claude writes and then tries to commit. Also tightens the direct-push guardrail's regex to kill a real-world false positive discovered while shipping this change.

### Added
- **`scan-commit.sh` PreToolUse hook (both variants)** — fires on `Bash` tool calls, inspects the command for `git commit`, runs `git diff --cached --unified=0` through the same regex set as `scan-secrets.sh`, and blocks (exit 2) on match. Reports matched pattern name(s) and the list of staged files. Word-boundary matching avoids false positives on `git commit-tree` plumbing.
- **Shared pattern file `patterns/secrets.json`** — single source of truth for credential regexes, loaded by both `scan-secrets.sh` (prompt) and `scan-commit.sh` (staged diff). Installs to `~/.claude/hooks/patterns/secrets.json`. Closes v0.4 WS2 (pattern extraction).
- **New CI scenario `scan-commit`** — functional test that stands up a throwaway git repo inside the sandboxed HOME and asserts seven response cases: clean diff allowed, AWS key blocked, `git status` passes through, `git commit-tree` plumbing not intercepted, `git add && git commit` chained form blocked, heredoc-wrapped commit message blocked, missing patterns file fails open.
- **New CI scenario `push-hook`** — functional test for the direct-push-to-protected-branch guardrail. 13 cases: 7 block (direct, force, master, production, `&&`-chained, `;`-chained, subshell-wrapped) and 6 allow (PR body with trigger phrase, echo commentary, grep searching for phrase, feature branch, `main`-prefixed branch name, non-push git command).

### Changed
- PreToolUse hook counts: **lite 3 → 4**, **full 5 → 6**.
- Both `scan-secrets.sh` scripts refactored to load patterns from `../patterns/secrets.json` (supports `$CLAUDE_GUARDRAILS_PATTERNS` override for testing). Behavior unchanged; pattern list and output format preserved.
- **Direct-push hook regex tightened** to only match `git push` at a command-boundary position (start of string, or after `&`, `|`, `;`, `(`). The old regex matched anywhere in the command string and false-positived on `gh pr create --body "... git push origin main ..."` — hit when creating this release's own PR. The trailing branch-name anchor also now requires whitespace / separator / EOS afterwards, so branches like `main-feature-branch` no longer trigger. Known regression: `sudo git push origin main` no longer matches — tradeoff documented.
- CI suite: 7 scenarios / 58 assertions → 9 scenarios / 89 assertions, all green.
- `install.sh` copies `patterns/secrets.json` + `scan-commit.sh`; `uninstall.sh` removes `~/.claude/hooks/scan-commit/` and `~/.claude/hooks/patterns/`.

## [0.3.3] — 2026-04-17

Alignment pass against [Trail of Bits' `claude-code-config`](https://github.com/trailofbits/claude-code-config) threat model and deny-rule coverage.

### Added
- **Privacy `env` flags in both variants** — `DISABLE_TELEMETRY=1`, `DISABLE_ERROR_REPORTING=1`, `CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY=1`. Intentionally does **not** set `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` because that flag also disables auto-updates.
- **Broader credential deny coverage** — both variants add `~/.kube/**` (cluster bearer tokens) and `~/.azure/**` (Azure CLI creds). `full` adds six crypto-wallet app-support paths (MetaMask, Exodus, Phantom, Solflare, Electrum on macOS + `~/.electrum/**` on Linux).
- **Redundant Bash deny rules** as belt-and-suspenders alongside the PreToolUse hooks: `Bash(sudo *)`, `Bash(mkfs *)`, `Bash(dd *)`, `Bash(rm -rf *)`.

### Changed
- Deny rule counts: **lite 15 → 21**, **full 28 → 40**.
- README "How It Works" restructured so `/sandbox` leads as the enforcement boundary and the other layers are framed explicitly as "can be bypassed." Adds a devcontainer pointer to Trail of Bits' companion repo for untrusted-code review sessions.
- CI test `get_deny_count()` expectations updated across all 7 scenarios; still 58/58 assertions green.

## [0.3.2] — 2026-04-17

### Added
- **`scan-secrets.sh` UserPromptSubmit hook** in both variants. Blocks prompts containing live credentials (AWS, GitHub, Anthropic, OpenAI, Google, Slack, Stripe, 1Password tokens; PEM private-key headers; BIP39 mnemonics; 64-hex private keys; `API_KEY=value` assignments). Prevents pasted secrets from reaching the model or being persisted to `~/.claude/projects/.../*.jsonl`. Pure bash + jq — no new runtime dependency. ~11 ms median per invocation.
- New `docs/maintenance.md` quarterly review checklist covering deny rules, PreToolUse hooks, the secret scanner, the prompt injection defender, and upstream threat research.
- v0.4 "Maintainability & Sustainability" plan in `docs/plan.md` — pattern test corpus, data-file extraction, upstream tracking.

### Fixed
- `tests/ci-test.sh` now forces `HOME` to a fresh `mktemp -d` at script start and aborts if `$HOME` matches real-home patterns (`/Users/*`, `/home/*`, `/root`). Replaces the previous `CI=true` environment-variable gate on `clean_claude_dir()`, which was bypassable and led to the deletion of a real user's `~/.claude/` during development.

### Changed
- README, `full/SETUP.md`, `lite/SETUP.md`, and `CLAUDE.md` updated to document the new UserPromptSubmit layer and the 6-layer defense-in-depth model.
- `install.sh` / `uninstall.sh` now handle `UserPromptSubmit` hooks in both variants (merge via jq on install, surgical removal on uninstall).
- CI test suite grew from 7 scenarios / ~40 assertions to 7 scenarios / 58 assertions; all green.

### Gitignore
- `.claude/settings.local.json` (Claude Code writes machine-specific permission grants here during local sessions).

## [0.3.0] — prior

Initial npm distribution. See git history (`babf128` and earlier) for the install script, uninstall script, and lite/full variant baseline.
