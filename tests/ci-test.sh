#!/usr/bin/env bash
# ci-test.sh — CI test runner for install/uninstall scenarios
# Usage: bash tests/ci-test.sh <scenario>
#
# Safety: this script ALWAYS runs with HOME overridden to a fresh temp dir.
# install.sh and uninstall.sh resolve ~/.claude via $HOME, so the tests
# cannot touch a real user home directory. There is no env-var escape hatch.
set -euo pipefail

SCENARIO="${1:?Usage: ci-test.sh <scenario>}"
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# --- Isolate HOME to a temp directory ---
# Create a throwaway $HOME for this test run. install.sh reads $HOME, so
# redirecting it here is sufficient to sandbox every file operation.
TEST_HOME="$(mktemp -d -t claude-guardrails-test.XXXXXX)"
export HOME="$TEST_HOME"

# Defence in depth: abort if $HOME ever resolves to anything that looks like
# a real user home (prevents regressions if someone refactors this file).
case "$HOME" in
  /Users/*|/home/*|/root)
    echo "FATAL: refusing to run with HOME=$HOME (looks like a real user home)"
    exit 1
    ;;
esac

cleanup() { rm -rf "$TEST_HOME"; }
trap cleanup EXIT

CLAUDE_DIR="$HOME/.claude"
SETTINGS="$CLAUDE_DIR/settings.json"
CLAUDE_MD="$CLAUDE_DIR/CLAUDE.md"

echo "Sandboxed HOME: $TEST_HOME"

# --- Helpers ---

PASS=0
FAIL=0

assert_eq() {
  local actual="$1" expected="$2" label="${3:-}"
  if [[ "$actual" == "$expected" ]]; then
    echo "  PASS: $label ($actual)"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $label — expected '$expected', got '$actual'"
    FAIL=$((FAIL + 1))
  fi
}

assert_file_exists() {
  local path="$1" label="${2:-file exists: $1}"
  if [[ -f "$path" ]]; then
    echo "  PASS: $label"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $label — file not found: $path"
    FAIL=$((FAIL + 1))
  fi
}

assert_file_not_exists() {
  local path="$1" label="${2:-file absent: $1}"
  if [[ ! -f "$path" ]]; then
    echo "  PASS: $label"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $label — file should not exist: $path"
    FAIL=$((FAIL + 1))
  fi
}

assert_dir_not_exists() {
  local path="$1" label="${2:-dir absent: $1}"
  if [[ ! -d "$path" ]]; then
    echo "  PASS: $label"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $label — directory should not exist: $path"
    FAIL=$((FAIL + 1))
  fi
}

assert_file_executable() {
  local path="$1" label="${2:-executable: $1}"
  if [[ -x "$path" ]]; then
    echo "  PASS: $label"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $label — file not executable: $path"
    FAIL=$((FAIL + 1))
  fi
}

assert_grep() {
  local file="$1" pattern="$2" label="${3:-grep match}"
  if grep -q "$pattern" "$file" 2>/dev/null; then
    echo "  PASS: $label"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $label — pattern '$pattern' not found in $file"
    FAIL=$((FAIL + 1))
  fi
}

assert_no_grep() {
  local file="$1" pattern="$2" label="${3:-grep no match}"
  if ! grep -q "$pattern" "$file" 2>/dev/null; then
    echo "  PASS: $label"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $label — pattern '$pattern' should not be in $file"
    FAIL=$((FAIL + 1))
  fi
}

# Claude Code silently discards any settings.json whose $schema is not the
# schemastore URL. This bug shipped undetected from initial commit through
# v0.3.4 and was fixed in PR #3. Every fresh-install scenario asserts this
# so a typo or bad merge never causes guardrails to become no-ops again.
EXPECTED_SCHEMA="https://json.schemastore.org/claude-code-settings.json"

get_schema() {
  jq -r '."$schema" // "(missing)"' "$SETTINGS"
}

get_deny_count() {
  jq '.permissions.deny // [] | length' "$SETTINGS"
}

get_pre_hook_count() {
  jq '.hooks.PreToolUse // [] | length' "$SETTINGS"
}

get_post_hook_count() {
  jq '.hooks.PostToolUse // [] | length' "$SETTINGS"
}

get_prompt_hook_count() {
  jq '.hooks.UserPromptSubmit // [] | length' "$SETTINGS"
}

clean_claude_dir() {
  # Safe by construction: $CLAUDE_DIR lives inside $TEST_HOME (a mktemp dir)
  # because we export HOME at script start. The case check above guarantees
  # we never reach this line with a real user home.
  rm -rf "$CLAUDE_DIR"
}

finish() {
  echo ""
  echo "Results: $PASS passed, $FAIL failed"
  if [[ "$FAIL" -gt 0 ]]; then
    exit 1
  fi
}

# --- Scenarios ---

test_lite_fresh() {
  echo "=== lite-fresh: Install lite on clean ~/.claude/ ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  assert_file_exists "$SETTINGS" "settings.json created"
  assert_eq "$(get_schema)" "$EXPECTED_SCHEMA" "\$schema is schemastore URL (lite)"
  assert_eq "$(get_deny_count)" "21" "deny rule count"
  assert_eq "$(get_pre_hook_count)" "4" "PreToolUse hook count"
  assert_eq "$(get_prompt_hook_count)" "1" "UserPromptSubmit hook count"
  assert_file_exists "$CLAUDE_DIR/hooks/scan-secrets/scan-secrets.sh" "scan-secrets script exists"
  assert_file_executable "$CLAUDE_DIR/hooks/scan-secrets/scan-secrets.sh" "scan-secrets script is executable"
  assert_file_exists "$CLAUDE_DIR/hooks/scan-commit/scan-commit.sh" "scan-commit script exists"
  assert_file_executable "$CLAUDE_DIR/hooks/scan-commit/scan-commit.sh" "scan-commit script is executable"
  assert_file_exists "$CLAUDE_DIR/hooks/patterns/secrets.json" "shared patterns file exists"
  assert_file_exists "$CLAUDE_MD" "CLAUDE.md created"
  assert_grep "$CLAUDE_MD" "# Security Rules" "CLAUDE.md contains Security Rules heading"

  finish
}

test_full_fresh() {
  echo "=== full-fresh: Install full on clean ~/.claude/ ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" full

  assert_file_exists "$SETTINGS" "settings.json created"
  assert_eq "$(get_schema)" "$EXPECTED_SCHEMA" "\$schema is schemastore URL (full)"
  assert_eq "$(get_deny_count)" "40" "deny rule count"
  assert_eq "$(get_pre_hook_count)" "6" "PreToolUse hook count"
  assert_eq "$(get_post_hook_count)" "1" "PostToolUse hook count"
  assert_eq "$(get_prompt_hook_count)" "1" "UserPromptSubmit hook count"
  assert_file_exists "$CLAUDE_DIR/hooks/prompt-injection-defender/prompt-injection-defender.sh" "defender script exists"
  assert_file_executable "$CLAUDE_DIR/hooks/prompt-injection-defender/prompt-injection-defender.sh" "defender script is executable"
  assert_file_exists "$CLAUDE_DIR/hooks/scan-secrets/scan-secrets.sh" "scan-secrets script exists"
  assert_file_executable "$CLAUDE_DIR/hooks/scan-secrets/scan-secrets.sh" "scan-secrets script is executable"
  assert_file_exists "$CLAUDE_DIR/hooks/scan-commit/scan-commit.sh" "scan-commit script exists"
  assert_file_executable "$CLAUDE_DIR/hooks/scan-commit/scan-commit.sh" "scan-commit script is executable"
  assert_file_exists "$CLAUDE_DIR/hooks/patterns/secrets.json" "shared patterns file exists"
  assert_file_exists "$CLAUDE_MD" "CLAUDE.md created"
  assert_grep "$CLAUDE_MD" "# Security Rules" "CLAUDE.md contains Security Rules heading"

  finish
}

test_lite_idempotent() {
  echo "=== lite-idempotent: Install lite twice, counts unchanged ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite
  bash "$REPO_DIR/install.sh" lite

  assert_eq "$(get_deny_count)" "21" "deny rule count after double install"
  assert_eq "$(get_pre_hook_count)" "4" "PreToolUse hook count after double install"
  assert_eq "$(get_prompt_hook_count)" "1" "UserPromptSubmit hook count after double install"
  assert_grep "$CLAUDE_MD" "# Security Rules" "CLAUDE.md still contains Security Rules"

  finish
}

test_lite_roundtrip() {
  echo "=== lite-roundtrip: Install lite then uninstall lite ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  # Sanity check install worked
  assert_eq "$(get_deny_count)" "21" "deny count after install"
  assert_eq "$(get_pre_hook_count)" "4" "PreToolUse count after install"
  assert_eq "$(get_prompt_hook_count)" "1" "UserPromptSubmit count after install"

  bash "$REPO_DIR/uninstall.sh" lite

  assert_eq "$(jq '.permissions.deny // [] | length' "$SETTINGS")" "0" "deny count after uninstall"
  assert_eq "$(jq '.hooks.PreToolUse // [] | length' "$SETTINGS")" "0" "PreToolUse count after uninstall"
  assert_eq "$(jq '.hooks.UserPromptSubmit // [] | length' "$SETTINGS")" "0" "UserPromptSubmit count after uninstall"
  assert_dir_not_exists "$CLAUDE_DIR/hooks/scan-secrets" "scan-secrets dir removed"
  assert_dir_not_exists "$CLAUDE_DIR/hooks/scan-commit" "scan-commit dir removed"
  assert_dir_not_exists "$CLAUDE_DIR/hooks/patterns" "patterns dir removed"
  # CLAUDE.md should be deleted (was only security rules)
  assert_file_not_exists "$CLAUDE_MD" "CLAUDE.md removed (was empty)"

  finish
}

test_full_roundtrip() {
  echo "=== full-roundtrip: Install full then uninstall full ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" full

  # Sanity check install worked
  assert_eq "$(get_deny_count)" "40" "deny count after install"
  assert_eq "$(get_pre_hook_count)" "6" "PreToolUse count after install"
  assert_eq "$(get_prompt_hook_count)" "1" "UserPromptSubmit count after install"

  bash "$REPO_DIR/uninstall.sh" full

  assert_eq "$(jq '.permissions.deny // [] | length' "$SETTINGS")" "0" "deny count after uninstall"
  assert_eq "$(jq '.hooks.PreToolUse // [] | length' "$SETTINGS")" "0" "PreToolUse count after uninstall"
  assert_eq "$(jq '.hooks.UserPromptSubmit // [] | length' "$SETTINGS")" "0" "UserPromptSubmit count after uninstall"
  assert_dir_not_exists "$CLAUDE_DIR/hooks/prompt-injection-defender" "defender dir removed"
  assert_dir_not_exists "$CLAUDE_DIR/hooks/scan-secrets" "scan-secrets dir removed"
  assert_dir_not_exists "$CLAUDE_DIR/hooks/scan-commit" "scan-commit dir removed"
  assert_dir_not_exists "$CLAUDE_DIR/hooks/patterns" "patterns dir removed"
  # CLAUDE.md should be deleted (was only security rules)
  assert_file_not_exists "$CLAUDE_MD" "CLAUDE.md removed (was empty)"

  finish
}

test_full_idempotent() {
  echo "=== full-idempotent: Install full twice, counts unchanged ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" full
  bash "$REPO_DIR/install.sh" full

  assert_eq "$(get_deny_count)" "40" "deny count after double install"
  assert_eq "$(get_pre_hook_count)" "6" "PreToolUse hook count after double install"
  assert_eq "$(get_post_hook_count)" "1" "PostToolUse hook count after double install"
  assert_eq "$(get_prompt_hook_count)" "1" "UserPromptSubmit hook count after double install"
  assert_grep "$CLAUDE_MD" "# Security Rules" "CLAUDE.md still contains Security Rules"

  finish
}

test_legacy_deny_migration() {
  echo "=== legacy-deny-migration: Space-form deny rules rewritten on upgrade ==="
  clean_claude_dir
  mkdir -p "$CLAUDE_DIR"

  # Seed the shape a pre-v0.4.1 install left behind: three shipped rules in
  # the dead space form, plus one custom rule the user wrote themselves.
  cat > "$SETTINGS" <<'EOF'
{
  "permissions": {
    "deny": [
      "Read ~/.ssh/**",
      "Read **/.env",
      "Edit ~/.claude/settings.json",
      "Read ~/my-custom-secret.txt"
    ]
  }
}
EOF

  bash "$REPO_DIR/install.sh" lite

  assert_eq "$(get_deny_count)" "22" "deny count after upgrade (21 + 1 custom, no legacy twins)"
  assert_eq "$(jq '[.permissions.deny[] | select(test("\\.ssh"))] | length' "$SETTINGS")" \
    "1" "only one ~/.ssh rule survives the upgrade"
  assert_eq "$(jq -r '.permissions.deny[] | select(test("ssh"))' "$SETTINGS")" \
    "Read(~/.ssh/**)" "legacy ~/.ssh rule rewritten to the parenthesised form"
  assert_eq "$(jq '[.permissions.deny[] | select(test("^[A-Za-z]+ ") and (test("my-custom") | not))] | length' "$SETTINGS")" \
    "0" "no shipped rule is left in the space form"
  assert_eq "$(jq '[.permissions.deny[] | select(. == "Read ~/my-custom-secret.txt")] | length' "$SETTINGS")" \
    "1" "custom rule preserved verbatim, not rewritten"

  # Uninstall must still subtract cleanly: only the custom rule remains.
  bash "$REPO_DIR/uninstall.sh" lite

  assert_eq "$(jq '.permissions.deny // [] | length' "$SETTINGS")" "1" "deny count after uninstall (custom preserved)"
  assert_eq "$(jq -r '.permissions.deny[0]' "$SETTINGS")" "Read ~/my-custom-secret.txt" "custom deny rule preserved"

  finish
}

test_merge_existing() {
  echo "=== merge-existing: Custom config preserved through install/uninstall ==="
  clean_claude_dir
  mkdir -p "$CLAUDE_DIR"

  # Seed CLAUDE.md with custom content
  cat > "$CLAUDE_MD" <<'EOF'
# My Project Rules

## Coding Style
- Use 2-space indentation
- Prefer const over let
EOF

  # Seed with 1 custom deny rule and 1 custom PreToolUse hook
  cat > "$SETTINGS" <<'EOF'
{
  "permissions": {
    "deny": [
      "Read ~/my-custom-secret.txt"
    ]
  },
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "bash -c 'echo custom hook'"
          }
        ]
      }
    ]
  }
}
EOF

  # Install lite on top of existing config
  bash "$REPO_DIR/install.sh" lite

  assert_eq "$(get_schema)" "$EXPECTED_SCHEMA" "\$schema set after merging into schemaless existing config"
  assert_eq "$(get_deny_count)" "22" "deny count after install (21 + 1 custom)"
  assert_eq "$(get_pre_hook_count)" "5" "hook count after install (4 + 1 custom)"
  assert_eq "$(get_prompt_hook_count)" "1" "UserPromptSubmit count after install"
  assert_grep "$CLAUDE_MD" "# My Project Rules" "CLAUDE.md custom content preserved after install"
  assert_grep "$CLAUDE_MD" "# Security Rules" "CLAUDE.md security section appended after install"

  # Uninstall lite — custom entries should survive
  bash "$REPO_DIR/uninstall.sh" lite

  assert_eq "$(jq '.permissions.deny // [] | length' "$SETTINGS")" "1" "deny count after uninstall (custom preserved)"
  assert_eq "$(jq '.hooks.PreToolUse // [] | length' "$SETTINGS")" "1" "hook count after uninstall (custom preserved)"
  assert_eq "$(jq '.hooks.UserPromptSubmit // [] | length' "$SETTINGS")" "0" "UserPromptSubmit removed after uninstall"

  # Verify it's actually the custom entries
  assert_eq "$(jq -r '.permissions.deny[0]' "$SETTINGS")" "Read ~/my-custom-secret.txt" "custom deny rule preserved"

  # Verify CLAUDE.md custom content survived uninstall
  assert_file_exists "$CLAUDE_MD" "CLAUDE.md still exists after uninstall"
  assert_grep "$CLAUDE_MD" "# My Project Rules" "CLAUDE.md custom content preserved after uninstall"
  assert_grep "$CLAUDE_MD" "Prefer const over let" "CLAUDE.md custom body preserved after uninstall"
  assert_no_grep "$CLAUDE_MD" "# Security Rules" "security section removed after uninstall"

  finish
}

test_scan_commit() {
  echo "=== scan-commit: Functional test of the installed PreToolUse hook ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  HOOK="$CLAUDE_DIR/hooks/scan-commit/scan-commit.sh"
  assert_file_executable "$HOOK" "scan-commit hook is executable"

  # Build a throwaway git repo inside the sandboxed HOME so the hook has
  # a real git index to inspect. Any diff/commit here is isolated from
  # the host by virtue of HOME being a mktemp dir.
  REPO="$HOME/scan-commit-fixture"
  mkdir -p "$REPO"
  ( cd "$REPO" \
      && git init -q \
      && git config user.email test@example.com \
      && git config user.name "Scan Commit Test" )

  # Case 1: clean staged diff — hook must allow (exit 0)
  echo "clean code here" > "$REPO/foo.js"
  ( cd "$REPO" && git add foo.js )
  CLEAN_INPUT="$(jq -n --arg cwd "$REPO" '{tool_input:{command:"git commit -m test"}, cwd:$cwd}')"
  if echo "$CLEAN_INPUT" | "$HOOK" >/dev/null 2>&1; then
    echo "  PASS: clean staged diff allowed (exit 0)"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: clean staged diff blocked (should have allowed)"
    FAIL=$((FAIL + 1))
  fi

  # Case 2: stage an AWS key — hook must block (exit 2)
  echo "AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE" >> "$REPO/foo.js"
  ( cd "$REPO" && git add foo.js )
  DIRTY_INPUT="$(jq -n --arg cwd "$REPO" '{tool_input:{command:"git commit -m test"}, cwd:$cwd}')"
  set +e
  echo "$DIRTY_INPUT" | "$HOOK" >/dev/null 2>&1
  EXIT=$?
  set -e
  assert_eq "$EXIT" "2" "staged AWS key blocked (exit 2)"

  # Case 3: non-commit Bash command — hook must pass through (exit 0)
  NON_COMMIT="$(jq -n --arg cwd "$REPO" '{tool_input:{command:"git status"}, cwd:$cwd}')"
  if echo "$NON_COMMIT" | "$HOOK" >/dev/null 2>&1; then
    echo "  PASS: non-commit command passed through (exit 0)"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: non-commit command blocked (should have passed through)"
    FAIL=$((FAIL + 1))
  fi

  # Case 4: `git commit-tree` plumbing — must not be misread as `git commit`
  PLUMBING="$(jq -n --arg cwd "$REPO" '{tool_input:{command:"git commit-tree deadbeef"}, cwd:$cwd}')"
  if echo "$PLUMBING" | "$HOOK" >/dev/null 2>&1; then
    echo "  PASS: git commit-tree plumbing not intercepted"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: git commit-tree was intercepted (false positive on word boundary)"
    FAIL=$((FAIL + 1))
  fi

  # Case 5: chained command `git add && git commit` with staged AWS key — must block.
  # Claude Code commonly bundles add + commit in a single Bash call, so the matcher
  # has to recognise `git commit` when it sits after `&&` rather than at the start.
  CHAINED="$(jq -n --arg cwd "$REPO" '{tool_input:{command:"git add foo.js && git commit -m wip"}, cwd:$cwd}')"
  set +e
  echo "$CHAINED" | "$HOOK" >/dev/null 2>&1
  EXIT=$?
  set -e
  assert_eq "$EXIT" "2" "chained add && commit with AWS key blocked"

  # Case 6: heredoc-wrapped commit message — Claude's default commit flow uses
  # `git commit -m "$(cat <<'EOF' ... EOF)"`. The embedded newlines and quotes
  # must not prevent the matcher from recognising the outer `git commit`.
  HEREDOC_CMD='git commit -m "$(cat <<'\''EOF'\''
wip message
EOF
)"'
  HEREDOC="$(jq -n --arg cmd "$HEREDOC_CMD" --arg cwd "$REPO" '{tool_input:{command:$cmd}, cwd:$cwd}')"
  set +e
  echo "$HEREDOC" | "$HOOK" >/dev/null 2>&1
  EXIT=$?
  set -e
  assert_eq "$EXIT" "2" "heredoc-wrapped commit with AWS key blocked"

  # Case 7: patterns file missing — must fail open (exit 0) rather than block
  # legitimate work. A broken install should not wedge every commit.
  PATTERNS_INSTALLED="$CLAUDE_DIR/hooks/patterns/secrets.json"
  mv "$PATTERNS_INSTALLED" "$PATTERNS_INSTALLED.bak"
  set +e
  echo "$DIRTY_INPUT" | "$HOOK" >/dev/null 2>&1
  EXIT=$?
  set -e
  mv "$PATTERNS_INSTALLED.bak" "$PATTERNS_INSTALLED"
  assert_eq "$EXIT" "0" "missing patterns file fails open"

  finish
}

test_scan_commit_cargo_lock() {
  echo "=== scan-commit-cargo-lock: Cargo.lock checksum exemption is narrow ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  HOOK="$CLAUDE_DIR/hooks/scan-commit/scan-commit.sh"
  assert_file_executable "$HOOK" "scan-commit hook is executable"

  # The full variant ships the same hook; a drift would silently split the rule.
  if cmp -s "$REPO_DIR/lite/scan-commit.sh" "$REPO_DIR/full/scan-commit.sh"; then
    echo "  PASS: lite and full scan-commit.sh are identical"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: lite and full scan-commit.sh differ"
    FAIL=$((FAIL + 1))
  fi

  # Fake 64-hex digest built at runtime so no literal lands in this source file.
  HEX="$(printf 'ab%.0s' $(seq 32))"
  [[ "${#HEX}" -eq 64 ]] || { echo "FATAL: fixture is not 64 chars"; exit 1; }

  REPO="$HOME/cargo-lock-fixture"
  INPUT="$(jq -n --arg cwd "$REPO" '{tool_input:{command:"git commit -m test"}, cwd:$cwd}')"

  # Fresh repo per case; stage "$2" holding the line "$3" under path "$1", run
  # the hook, assert its exit code "$4".
  run_case() {
    local path="$1" content="$2" expected="$3" label="$4" code
    rm -rf "$REPO"
    mkdir -p "$REPO"
    ( cd "$REPO" && git init -q && git config user.email test@example.com \
        && git config user.name "Scan Commit Test" \
        && mkdir -p "$(dirname "$path")" \
        && printf '%s\n' "$content" > "$path" \
        && git add "$path" )
    set +e
    echo "$INPUT" | "$HOOK" >/dev/null 2>&1
    code=$?
    set -e
    assert_eq "$code" "$expected" "$label"
  }

  CK="checksum = \"$HEX\""

  # Exempt: the exact Cargo.lock checksum shape, at the root and nested.
  run_case "Cargo.lock" "$CK" "0" "Cargo.lock checksum line allowed"
  run_case "crates/app/Cargo.lock" "$CK" "0" "nested Cargo.lock checksum line allowed"

  # Still blocked: same digest, wrong file.
  run_case "config.toml" "$CK" "2" "checksum line in config.toml still blocked"
  run_case "NotCargo.lock" "$CK" "2" "NotCargo.lock checksum line still blocked"
  run_case "Cargo.lock.bak" "$CK" "2" "Cargo.lock.bak checksum line still blocked"
  run_case "Cargo.lock/config.toml" "$CK" "2" "file under a Cargo.lock directory still blocked"

  # Still blocked: right file, different line shape.
  run_case "Cargo.lock" "key = \"$HEX\"" "2" "Cargo.lock line with key = shape still blocked"
  run_case "Cargo.lock" "checksum = \"$HEX\" # x" "2" "Cargo.lock checksum with trailing text still blocked"
  run_case "Cargo.lock" "  checksum = \"$HEX\"" "2" "Cargo.lock checksum with leading space still blocked"

  # Still blocked: the exemption covers lowercase hex only. Cargo writes
  # lowercase digests, so uppercase or mixed case is not a lockfile checksum.
  HEX_UPPER="$(printf '%s' "$HEX" | tr 'a-f' 'A-F')"
  HEX_MIXED="AB${HEX:2}"
  run_case "Cargo.lock" "checksum = \"$HEX_UPPER\"" "2" "Cargo.lock uppercase-hex checksum still blocked"
  run_case "Cargo.lock" "checksum = \"$HEX_MIXED\"" "2" "Cargo.lock mixed-case-hex checksum still blocked"

  # Spoofing: an added content line that reads like a Cargo.lock header must not
  # flip the exemption on for the file that carries it.
  run_case "config.toml" "$(printf '++ b/Cargo.lock\n%s' "$CK")" "2" "spoofed +++ header line does not exempt"

  # A mixed commit: Cargo.lock checksum passes, a real-shaped secret in the
  # same Cargo.lock still blocks.
  rm -rf "$REPO"
  mkdir -p "$REPO"
  ( cd "$REPO" && git init -q && git config user.email test@example.com \
      && git config user.name "Scan Commit Test" \
      && printf '%s\n%s\n' "$CK" "AWS_ACCESS_KEY_ID=AKIA$(printf 'A%.0s' $(seq 16))" > Cargo.lock \
      && git add Cargo.lock )
  set +e
  echo "$INPUT" | "$HOOK" >/dev/null 2>&1
  EXIT=$?
  set -e
  assert_eq "$EXIT" "2" "other secret in Cargo.lock still blocked"

  # A content line starting with "++ " shows in the diff as "+++ ..."; inside a
  # hunk it is an added line, not a file header, so it is scanned.
  AK="AKIA$(printf 'A%.0s' $(seq 16))"
  run_case "trace.log" "++ $AK" "2" "key on a ++ content line blocked"
  run_case "trace.log" "++ $HEX" "2" "64-hex on a ++ content line blocked"

  # Digest exemptions, 64-hex pattern only: lockfiles and checksum files by
  # basename, and a 64-hex run right after a sha256 marker.
  for f in uv.lock poetry.lock Pipfile.lock package-lock.json npm-shrinkwrap.json \
      pnpm-lock.yaml yarn.lock bun.lock go.sum Gemfile.lock flake.lock \
      composer.lock Package.resolved SHA256SUMS dist/app.tar.gz.sha256; do
    run_case "$f" "$HEX  app.tar.gz" "0" "64-hex in $f allowed"
  done
  run_case "sub/uv.lock" "$HEX" "0" "64-hex in nested uv.lock allowed"
  for m in "sha256:$HEX" "sha256: $HEX" "sha256=$HEX" "sha256-$HEX" \
      "sha256 \"$HEX\"" "sha256 '$HEX'"; do
    run_case "notes.txt" "digest $m" "0" "marked digest allowed: ${m%"$HEX"*}"
  done

  # Still blocked: other patterns, unmarked digests, near-miss names.
  run_case "uv.lock" "token = \"$AK\"" "2" "key inside uv.lock still blocked"
  run_case "notes.txt" "sha256:$HEX $AK" "2" "key on a marked line still blocked"
  run_case "notes.txt" "sha256:$HEX $HEX" "2" "second unmarked 64-hex on a marked line still blocked"
  run_case "notes.txt" "digest $HEX" "2" "bare 64-hex in a normal file still blocked"
  run_case "notes.txt" "sha512:$HEX" "2" "64-hex after a non-sha256 marker still blocked"
  run_case "uv.lock.bak" "$HEX" "2" "64-hex in uv.lock.bak still blocked"

  # Digest keys, 64-hex pattern only: the value of a key named exactly sha256 or
  # *_sha256 passes, with key or value quoted or not. Any other key blocks.
  run_case "map.yml" "source_sha256: $HEX" "0" "source_sha256: <hex> allowed"
  run_case "responsibilities.json" "  \"source_sha256\": \"$HEX\"," "0" "JSON source_sha256 allowed"
  run_case "a.json" "    \"config_sha256\":\"$HEX\"," "0" "indented compact *_sha256 allowed"
  run_case "a.json" "  \"sha256\": \"$HEX\"" "0" "JSON sha256 allowed"
  run_case "map.yml" "source_sha256: '$HEX'" "0" "single-quoted YAML source_sha256 allowed"
  run_case "a.toml" "sha256 = \"$HEX\"" "0" "TOML sha256 allowed"
  run_case "map.yml" "api_key: $HEX" "2" "api_key: <hex> still blocked"
  run_case "a.json" "  \"api_key\": \"$HEX\"" "2" "JSON api_key still blocked"
  run_case "notes.txt" "$HEX" "2" "bare 64-hex still blocked"
  run_case "a.json" "  \"$HEX\"" "2" "quoted bare 64-hex still blocked"
  local key
  for key in sha256_secret source_sha256_key apisha256 api-sha256 api.sha256 SOURCE_SHA256; do
    run_case "a.json" "  \"$key\": \"$HEX\"" "2" "JSON $key still blocked"
  done
  run_case "a.json" "\"source_sha256\": \"0x$HEX\"" "2" "0x-prefixed value under source_sha256 still blocked"
  run_case "a.json" "{\"source_sha256\": \"$HEX\", \"api_key\": \"$HEX\"}" "2" "second key on a source_sha256 line still blocked"
  run_case "a.json" "\"source_sha256\": \"$HEX\",
\"$HEX\"" "2" "bare 64-hex line after a digest line still blocked"
  run_case "a.json" "\"source_sha256\":
\"$HEX\"" "2" "value on the line after its digest key still blocked"
  run_case "a.json" "\"source_sha256\": \"$AK\"" "2" "key under source_sha256 still blocked"

  # The whole line must be the digest key, the separator, 64 hex, and at most a
  # comma. A key that only ends in the word sha256 blocks.
  for key in "api_key sha256" "password sha256" "foo sha256" "foo/sha256" "foo:sha256"; do
    run_case "a.json" "  \"$key\": \"$HEX\"" "2" "JSON \"$key\" still blocked"
  done
  local lead
  for lead in "api_key sha256 = " "foo sha256 : " "foo/sha256 = " "api_key sha256 = \"" "api_key \"sha256\": "; do
    run_case "a.env" "$lead$HEX" "2" "${lead}<hex> still blocked"
  done
  run_case "a.json" "\"sha256': \"$HEX\"" "2" "mismatched key quotes still blocked"
  run_case "a.json" "\"sha256\": \"$HEX\" x" "2" "text after the value still blocked"
  run_case "a.json" "{\"config_sha256\":\"$HEX\"}" "2" "compact JSON object on one line still blocked"
  run_case "a.json" "\"sha256\": \"$HEX\", \"k\": 1" "2" "second key after the digest key still blocked"

  # Documented limit, unchanged from main: the older "sha256: " marker mask
  # passes an unquoted line whatever precedes the word.
  run_case "a.env" "api_key sha256: $HEX" "0" "limit (same on main): api_key sha256: <hex>"
  run_case "a.env" "foo sha256: $HEX" "0" "limit (same on main): foo sha256: <hex>"

  # codex-hooks.json is a hooks manifest whose values are SHA-256 trust pins of
  # hook scripts. For the 64-hex pattern only, a run is exempt when the file's
  # basename is exactly codex-hooks.json AND the run sits in the pin shape
  # '^<64 lowercase hex> ' (single quote, caret, run, space, single quote).
  PIN="hash_file \"\${PLUGIN_ROOT}/hooks/demo-hook.sh\" | /usr/bin/grep -q '^$HEX ' || exit 2"
  PIN2="$PIN; hash_file \"\${PLUGIN_ROOT}/hooks/other-hook.sh\" | /usr/bin/grep -q '^$HEX ' && true"
  run_case "hooks/codex-hooks.json" "$PIN" "0" "pin-shaped line in hooks/codex-hooks.json allowed"
  run_case "codex-hooks.json" "$PIN" "0" "pin-shaped line in root codex-hooks.json allowed"
  run_case "hooks/codex-hooks.json" "$PIN2" "0" "line with two pins in codex-hooks.json allowed"
  run_case "hooks/codex-hooks.json" "$PIN
$PIN" "0" "two pin lines in codex-hooks.json allowed"

  # Still blocked: right file, hex outside the pin shape.
  run_case "hooks/codex-hooks.json" "\"hooks/demo-hook.sh\": \"$HEX\"" "2" "bare manifest-shaped 64-hex in codex-hooks.json still blocked"
  run_case "hooks/codex-hooks.json" "$PIN $HEX" "2" "second bare 64-hex on a pin line still blocked"
  run_case "hooks/codex-hooks.json" "$PIN2 \"$HEX\"" "2" "bare 64-hex after two pins still blocked"
  run_case "hooks/codex-hooks.json" "grep -q \"^$HEX \" || exit 2" "2" "double-quoted caret run in codex-hooks.json still blocked"
  run_case "hooks/codex-hooks.json" "grep -q '$HEX ' || exit 2" "2" "single-quoted run without caret still blocked"
  run_case "hooks/codex-hooks.json" "grep -q '^$HEX' || exit 2" "2" "pin shape without the trailing space still blocked"
  run_case "hooks/codex-hooks.json" "grep -q '^$HEX_UPPER ' || exit 2" "2" "uppercase pin-shaped run still blocked"
  run_case "hooks/codex-hooks.json" "$PIN k=$AK" "2" "key on a pin line in codex-hooks.json still blocked"
  run_case "hooks/codex-hooks.json" "$PIN
k=$AK" "2" "key on the next line of codex-hooks.json still blocked"

  # Still blocked: the same real-shape line in any other file.
  run_case "notes.json" "$PIN" "2" "pin-shaped line in notes.json still blocked"
  run_case "hooks/other.json" "$PIN" "2" "pin-shaped line in hooks/other.json still blocked"
  run_case "hooks/codex-hooks.json.bak" "$PIN" "2" "pin-shaped line in codex-hooks.json.bak still blocked"
  run_case "hooks/my-codex-hooks.json" "$PIN" "2" "pin-shaped line in my-codex-hooks.json still blocked"
  run_case "codex-hooks.json/config.json" "$PIN" "2" "pin-shaped line under a codex-hooks.json directory still blocked"

  # The 64-hex rule needs a run of exactly 64 hex characters with no hex
  # neighbour, so a 63 or 65 character run never matches it, pin-shaped or not.
  # Those lines pass in any file: the mask is not what lets them through.
  HEX63="${HEX:1}"
  HEX65="${HEX}a"
  run_case "hooks/codex-hooks.json" "grep -q '^$HEX63 ' || exit 2" "0" "63-char pin-shaped run in codex-hooks.json not matched by the rule"
  run_case "hooks/codex-hooks.json" "grep -q '^$HEX65 ' || exit 2" "0" "65-char pin-shaped run in codex-hooks.json not matched by the rule"
  run_case "notes.json" "grep -q '^$HEX65 ' || exit 2" "0" "65-char run in notes.json not matched by the rule"
  run_case "notes.json" "grep -q '^$HEX63 ' || exit 2" "0" "63-char run in notes.json not matched by the rule"

  # Timing: a timed-out hook lets the commit through, so a long line full of
  # sha256 markers must scan fast. Stage the file awk program "$1" prints, run
  # the hook in its own process group (killed after 10 s), and assert it exits
  # "$2" in under 2 s.
  run_timed() {
    local prog="$1" expected="$2" label="$3" file="${4:-big.json}" out
    rm -rf "$REPO"
    mkdir -p "$REPO"
    ( cd "$REPO" && git init -q && git config user.email test@example.com \
        && git config user.name "Scan Commit Test" \
        && mkdir -p "$(dirname "$file")" && awk -v h="$HEX" "BEGIN { $prog }" > "$file" && git add "$file" )
    out="$(echo "$INPUT" | perl -MTime::HiRes=time -e '
      my $t = time; my $pid = fork;
      if (!$pid) { setpgrp; exec @ARGV }
      local $SIG{ALRM} = sub { kill "KILL", -$pid };
      alarm 10; waitpid $pid, 0;
      printf "%s %d\n", ($? & 127 ? "timeout" : $? >> 8), (time - $t) * 1000' "$HOOK")"
    echo "  ($label: exit ${out% *}, ${out#* } ms)"
    assert_eq "${out% *} $([[ ${out#* } -lt 2000 ]] && echo fast || echo slow)" "$expected fast" "$label"
  }
  run_timed 'printf "["; for (i = 0; i < 30000; i++) printf "\"sha256:%s\",", h; print "0]"' \
    "0" "2.2 MB line of 30k sha256-marked digests scans in <2s"
  run_timed 'for (i = 0; i < 200000; i++) printf "sha256:a"; print ""' \
    "0" "1.6 MB line of sha256:a scans in <2s"
  run_timed 'for (i = 0; i < 200000; i++) printf "_AUDIENCE"; print ""' \
    "0" "1.8 MB key-like line in wrangler.jsonc scans in <2s" "wrangler.jsonc"

  # Cloudflare Access audience tags, 64-hex pattern only: a public identifier.
  # It passes only in wrangler.toml, wrangler.json or wrangler.jsonc, on a line
  # that is nothing but a key, the separator, the quoted value and an optional
  # comma, where the key ends in _AUDIENCE or is aud or AUD.
  local aud="    \"OPS_AUDIENCE\": \"$HEX\","

  # Stage every "<path> <content>" pair in one fresh repo, run the hook, assert
  # exit code "$2".
  aud_case() {
    local label="$1" expected="$2" code
    shift 2
    rm -rf "$REPO"
    mkdir -p "$REPO"
    ( cd "$REPO" && git init -q && git config user.email test@example.com \
        && git config user.name "Scan Commit Test" \
        && while [[ $# -ge 2 ]]; do
             mkdir -p "$(dirname "$1")" && printf '%s\n' "$2" > "$1"
             shift 2
           done \
        && git add -A -f )
    set +e
    echo "$INPUT" | "$HOOK" >/dev/null 2>&1
    code=$?
    set -e
    assert_eq "$code" "$expected" "$label"
  }

  aud_case "audience: three pilot wrangler.jsonc lines allowed" 0 \
    apps/customs/worker/inside/wrangler.jsonc "$aud" \
    apps/translate/worker/inside/wrangler.jsonc "$aud" \
    apps/parkdesk/worker/inside/wrangler.jsonc "$aud"
  aud_case "audience: wrangler.json last key without comma allowed" 0 wrangler.json "  \"OPS_AUDIENCE\": \"$HEX\""
  aud_case "audience: wrangler.toml bare key allowed" 0 wrangler.toml "OPS_AUDIENCE = \"$HEX\""
  aud_case "audience: wrangler.toml literal string allowed" 0 wrangler.toml "OPS_AUDIENCE = '$HEX'"
  aud_case "audience: \"aud\" allowed" 0 wrangler.jsonc "  \"aud\": \"$HEX\","
  aud_case "audience: \"AUD\" allowed" 0 wrangler.jsonc "  \"AUD\": \"$HEX\","
  aud_case "audience: CRLF line allowed" 0 wrangler.jsonc "$aud"$'\r'
  # The wrangler mark must not switch off the digest-key exemption.
  aud_case "audience: sha256 key in wrangler.toml still allowed" 0 wrangler.toml "sha256 = \"$HEX\""
  aud_case "audience: *_sha256 key in wrangler.jsonc still allowed" 0 wrangler.jsonc "  \"source_sha256\": \"$HEX\","

  # Still blocked: same value, other key.
  for key in api_key OPS_SECRET AUDIENCE OPS_AUDIENCE_KEY OPS_AUDIENCES ops_audience Aud MY_AUD OPS_AUD aud_secret OPS-X_AUDIENCE; do
    aud_case "audience: wrangler.jsonc key $key still blocked" 2 wrangler.jsonc "  \"$key\": \"$HEX\","
  done
  # Still blocked: same line, other file.
  local f
  for f in a.json .env .env.production .dev.vars wrangler.yaml wrangler.jsonc.bak \
      my-wrangler.toml Wrangler.toml wrangler.toml/config notes.txt; do
    aud_case "audience: OPS_AUDIENCE line in $f still blocked" 2 "$f" "$aud"
  done
  aud_case "audience: .env assignment still blocked" 2 .env "OPS_AUDIENCE=$HEX"
  aud_case "audience: .env quoted assignment still blocked" 2 .env "OPS_AUDIENCE=\"$HEX\""
  # Still blocked: the line holds more than the key and the value.
  aud_case "audience: second key on the audience line still blocked" 2 wrangler.jsonc "{\"OPS_AUDIENCE\": \"$HEX\", \"api_key\": \"$HEX\"}"
  aud_case "audience: comment after the value still blocked" 2 wrangler.jsonc "$aud // $HEX"
  aud_case "audience: bare 64-hex line after it still blocked" 2 wrangler.jsonc "$aud
  \"$HEX\""
  aud_case "audience: value on the line after its key still blocked" 2 wrangler.jsonc "  \"OPS_AUDIENCE\":
  \"$HEX\""
  aud_case "audience: unquoted value still blocked" 2 wrangler.toml "OPS_AUDIENCE = $HEX"
  aud_case "audience: 0x-prefixed value still blocked" 2 wrangler.jsonc "  \"OPS_AUDIENCE\": \"0x$HEX\","
  aud_case "audience: fake AWS key under OPS_AUDIENCE still blocked" 2 wrangler.jsonc "  \"OPS_AUDIENCE\": \"$AK\","
  # The exemption ends with the wrangler file, and no file can forge the mark.
  aud_case "audience: .env next to a good wrangler.jsonc still blocked" 2 wrangler.jsonc "$aud" .env "OPS_AUDIENCE=$HEX"
  aud_case "audience: later file after wrangler.jsonc still blocked" 2 wrangler.jsonc "$aud" z.json "$aud"
  aud_case "audience: forged mark byte in another file still blocked" 2 a.json $'\004'"$aud"

  # Repokit channel lines, 64-hex pattern only: the public checksums in
  # repokit/channel.txt pass, on a line of the exact form Repokit writes.
  chan_case() { local want="$1" label="$2"; shift 2; aud_case "channel: $label" "$want" "$@"; }
  local H="$HEX" NL=$'\n' UP D64 KEY="$AK" PEM T0 SIG SUMS START ROBOT F k
  UP="$(printf 'AB%.0s' $(seq 32))"
  D64="$(printf '12%.0s' $(seq 32))"
  PEM="$(printf -- '-----BEGIN %s KEY-----' 'RSA PRIVATE')"
  T0=2026-12-27T08:17:20Z
  SIG="owner:$(printf 'Ab+/%.0s' $(seq 21))Ab=="
  SUMS="darwin_arm64=$H darwin_amd64=$H linux_amd64=$H linux_arm64=$H"
  START="1 $T0 start 0.24.0 $SUMS before=$H $SIG"
  ROBOT="${SIG/owner:/robot:}"
  F=repokit/channel.txt
  # Each line form that Repokit writes.
  chan_case 0 "header and start line" $F "repokit-channel 1${NL}$START"
  chan_case 0 "the folder repokit deeper in the repo" src/$F "$START"
  chan_case 0 "trial line" $F "2 $T0 trial 0.25.0-rc.1 back-to 0.24.0 $SUMS before=$H $SIG"
  chan_case 0 "stop line, robot key" $F "3 $T0 stop 0.25.0 before=$H $ROBOT"
  chan_case 0 "unsafe line" $F "3 $T0 unsafe 0.25.0 before=$H $SIG"
  chan_case 0 "go line" $F "4 $T0 go 2 before=$H $ROBOT"
  chan_case 0 "date line" $F "5 $T0 date before=$H $ROBOT"
  chan_case 0 "revoke line, spare key" $F "6 $T0 revoke owner before=$H ${SIG/owner:/spare:}"
  # The same line in another file.
  for f in channel.txt notes.txt other/channel.txt repokit/notes.txt repokit/channel.txt.bak repokit/my-channel.txt my-repokit/channel.txt Repokit/channel.txt repokit/sub/channel.txt repokit/channel.txt/x .env; do
    chan_case 2 "still blocked: start line in $f" "$f" "$START"
  done
  # A 64-hex value anywhere else in the file or on the line.
  chan_case 2 "still blocked: bare 64-hex line" $F "$START${NL}$H"
  chan_case 2 "still blocked: api_key line" $F "$START${NL}api_key=$H"
  chan_case 2 "still blocked: a known key alone on a line" $F "before=$H"
  chan_case 2 "still blocked: the four sums with no line around them" $F "$SUMS"
  for k in api_key windows_amd64 xbefore Before darwin_arm64e; do
    chan_case 2 "still blocked: $k in place of before" $F "5 $T0 date $k=$H $ROBOT"
    chan_case 2 "still blocked: $k in place of the first sum" $F "${START/darwin_arm64=/$k=}"
    chan_case 2 "still blocked: $k added to a good line" $F "${START/ before=/ $k=$H before=}"
  done
  chan_case 2 "still blocked: 64-hex after the signature" $F "$START $H"
  chan_case 2 "still blocked: 64-hex before the number" $F "$H $START"
  chan_case 2 "still blocked: 64-hex as the line number" $F "$D64 $T0 date before=$H $ROBOT"
  chan_case 2 "still blocked: 64-hex as the go number" $F "4 $T0 go $D64 before=$H $ROBOT"
  chan_case 2 "still blocked: 64-hex in the version" $F "${START/0.24.0/0.24.0-$H}"
  chan_case 2 "still blocked: 64-hex inside the signature" $F "5 $T0 date before=$H robot:$H$(printf 'Z%.0s' $(seq 22))=="
  chan_case 2 "still blocked: 64-hex in place of the signature" $F "5 $T0 date before=$H robot:$H"
  chan_case 2 "still blocked: no signature" $F "5 $T0 date before=$H"
  chan_case 2 "still blocked: another signer" $F "${START/owner:/thief:}"
  chan_case 2 "still blocked: a sum missing" $F "${START/ linux_arm64=$H/}"
  chan_case 2 "still blocked: a sum twice" $F "${START/ before=/ linux_arm64=$H before=}"
  chan_case 2 "still blocked: sums on a stop line" $F "3 $T0 stop 0.25.0 $SUMS before=$H $SIG"
  chan_case 2 "still blocked: capital hex" $F "5 $T0 date before=$UP $ROBOT"
  chan_case 2 "still blocked: 0x before the value" $F "5 $T0 date before=0x$H $ROBOT"
  chan_case 2 "still blocked: leading space" $F " $START"
  chan_case 2 "still blocked: trailing text" $F "$START # note"
  chan_case 2 "still blocked: carriage return" $F "$START"$'\r'
  # Every other pattern still reads the line.
  chan_case 2 "still blocked: fake AWS key on a line of its own" $F "$START${NL}k=$KEY"
  chan_case 2 "still blocked: fake AWS key after a good line" $F "$START $KEY"
  chan_case 2 "still blocked: fake AWS key as the version suffix of a good line" $F "${START/0.24.0/0.24.0-$KEY}"
  chan_case 2 "still blocked: PEM header" $F "$START${NL}$PEM"
  # The mark ends with the file, and no file can forge it.
  chan_case 2 "still blocked: a later file after the channel file" $F "$START" repokit/z.txt "$START"
  chan_case 2 "still blocked: a .env next to the channel file" $F "$START" .env "TOKEN=$H"
  chan_case 2 "still blocked: forged mark byte in another file" a.txt $'\005'"$START"
  chan_case 2 "still blocked: forged mark byte in the channel file" $F $'\005'"$START"
  chan_case 0 "digest key in the channel file, as in any file" $F "sha256 = \"$H\""
  run_timed 'printf "1 2026-12-27T08:17:20Z start 0.24.0-"; for (i = 0; i < 400000; i++) printf "a."; print ""' \
    "0" "800 KB line that almost has the channel form scans in <2s" "repokit/channel.txt"

  # Invalid UTF-8 under a UTF-8 locale: BSD awk used to abort on the bad byte,
  # cutting the scan short so a key on a later line passed.
  U8="$(locale -a 2>/dev/null | grep -iE '^(en_US|C)\.utf-?8$' | head -1)"
  U8="${U8:-C.UTF-8}"
  BAD=$'bad \xff\xfe byte'
  LANG="$U8" LC_ALL="$U8" run_case "notes.txt" "$(printf '%s\n%s' "$BAD" "$AK")" "2" "key after an invalid UTF-8 line blocked"
  LANG="$U8" LC_ALL="$U8" run_case "notes.txt" "$(printf '%s\nclean' "$BAD")" "0" "invalid UTF-8 with clean content allowed"

  # Fail closed: a scan stage that fails, or awk output without its "\002"
  # line, blocks the commit instead of passing it.
  STUBS="$HOME/scan-stubs"
  mkdir -p "$STUBS/awk-fails" "$STUBS/awk-empty"
  printf '#!/bin/sh\ncat >/dev/null\nexit 1\n' > "$STUBS/awk-fails/awk"
  printf '#!/bin/sh\ncat >/dev/null\nexit 0\n' > "$STUBS/awk-empty/awk"
  chmod +x "$STUBS/awk-fails/awk" "$STUBS/awk-empty/awk"
  printf '{not json' > "$STUBS/bad-patterns.json"
  PATH="$STUBS/awk-fails:$PATH" run_case "notes.txt" "clean" "2" "failing awk blocks (fail closed)"
  PATH="$STUBS/awk-empty:$PATH" run_case "notes.txt" "clean" "2" "awk output without the separator blocks (fail closed)"
  CLAUDE_GUARDRAILS_PATTERNS="$STUBS/bad-patterns.json" run_case "notes.txt" "clean" "2" "invalid patterns JSON blocks (fail closed)"

  finish
}

test_scan_commit_target_repo() {
  echo "=== scan-commit-target-repo: hook scans the repo the commit targets ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  HOOK="$CLAUDE_DIR/hooks/scan-commit/scan-commit.sh"
  assert_file_executable "$HOOK" "scan-commit hook is executable"

  # Fake 64-hex secret built at runtime so no literal lands in this source file.
  HEX="$(printf 'ab%.0s' $(seq 32))"
  [[ "${#HEX}" -eq 64 ]] || { echo "FATAL: fixture is not 64 chars"; exit 1; }

  BASE="$HOME/target-repo"
  A="$BASE/repoA"
  B="$BASE/repoB"
  SP="$BASE/repo b"

  # Fresh repo at "$1" with f.txt staged; "dirty" stages the secret, else clean.
  fresh_repo() {
    rm -rf "$1"
    mkdir -p "$1"
    ( cd "$1" && git init -q && git config user.email test@example.com \
        && git config user.name "Scan Commit Test" )
    if [[ "$2" == "dirty" ]]; then
      printf 'token = %s\n' "$HEX" > "$1/f.txt"
    else
      printf 'clean\n' > "$1/f.txt"
    fi
    ( cd "$1" && git add f.txt )
  }

  # Run the hook on command "$1" with payload cwd "$2"; assert exit "$3".
  run_cmd() {
    local cmd="$1" cwd="$2" expected="$3" label="$4" input code
    input="$(jq -n --arg cmd "$cmd" --arg cwd "$cwd" '{tool_input:{command:$cmd}, cwd:$cwd}')"
    set +e
    echo "$input" | "$HOOK" >/dev/null 2>&1
    code=$?
    set -e
    assert_eq "$code" "$expected" "$label"
  }

  # git -C: secret staged only in repoB, payload cwd is a clean repoA.
  fresh_repo "$A" clean
  fresh_repo "$B" dirty
  run_cmd "git -C $B commit -m x" "$A" "2" "git -C <repoB> commit scans repoB (blocked)"
  run_cmd "git -C ../repoB commit -m x" "$A" "2" "git -C relative path resolves against cwd (blocked)"
  run_cmd "git -c user.name=\"A B\" -C \"$B\" commit -m x" "$A" "2" "git -c k=\"v w\" -C \"<repoB>\" commit (blocked)"
  run_cmd "git -C $B commit-tree deadbeef" "$A" "0" "git -C <repoB> commit-tree not intercepted"
  run_cmd "cd $BASE && git -C repoB commit -m x" "$A" "2" "cd then relative -C composes (blocked)"
  run_cmd "git -C $B commit -m \"docs: git commit flow\"" "$A" "2" "\"git commit\" inside the message does not hide -C (blocked)"

  # cd && git commit: the same command string, moving only the secret. The
  # payload cwd is always scanned (fail closed), so a secret staged in the
  # session repo blocks a commit in another repo too.
  CD_CMD="cd $B && git add f.txt && git commit -m x"
  fresh_repo "$A" clean
  fresh_repo "$B" clean
  run_cmd "$CD_CMD" "$A" "0" "cd <repoB> && commit, no secret staged anywhere (allowed)"
  fresh_repo "$A" dirty
  run_cmd "$CD_CMD" "$A" "2" "cd <repoB> && commit still blocks on the cwd repo's secret (fail closed)"
  fresh_repo "$A" clean
  fresh_repo "$B" dirty
  run_cmd "$CD_CMD" "$A" "2" "cd <repoB> && commit scans repoB (blocked)"
  run_cmd "cd ../repoB && git commit -m x" "$A" "2" "relative cd resolves against cwd (blocked)"
  run_cmd "cd ~/target-repo/repoB && git commit -m x" "$A" "2" "cd ~/<path> expands to HOME (blocked)"
  run_cmd "cd /tmp; cd $B; git commit -m x" "$A" "2" "last cd before the commit wins (blocked)"
  fresh_repo "$SP" dirty
  run_cmd "cd \"$SP\" && git commit -m x" "$A" "2" "cd \"<path with space>\" (blocked)"
  run_cmd "git -C '$SP' commit -m x" "$A" "2" "git -C '<path with space>' (blocked)"

  # Bypass shapes against a single-target parser: the session repo is clean
  # and the secret sits in the repo the commit really lands in.
  C="$BASE/repoC"
  fresh_repo "$SP" clean
  fresh_repo "$C" clean
  run_cmd "git -C $C commit -m decoy; cd $B && git commit -m x" "$A" "2" "decoy git -C <clean repo> commit before the real one (blocked)"
  run_cmd "git -C $C commit --dry-run -m d && git -C $B commit -m x" "$A" "2" "second git -C commit in the command is scanned (blocked)"
  run_cmd "cd -P -- $B && git commit -m x" "$A" "2" "cd -P -- <repoB>: option words do not hide the target (blocked)"
  fresh_repo "$B" clean
  fresh_repo "$SP" dirty
  run_cmd "cd $BASE/repo\\ b && git commit -m x" "$A" "2" "cd <path\\ with\\ escaped\\ space> (blocked)"

  # The block message names the repo that holds the secret, and only that one.
  fresh_repo "$SP" clean
  fresh_repo "$B" dirty
  set +e
  MSG="$(jq -n --arg cmd "cd $B && git commit -m x" --arg cwd "$A" '{tool_input:{command:$cmd}, cwd:$cwd}' \
    | "$HOOK" 2>&1 >/dev/null)"
  set -e
  A_REAL="$(cd "$A" && pwd -P)"
  B_REAL="$(cd "$B" && pwd -P)"
  if [[ "$MSG" == *"Repository: $B_REAL"* && "$MSG" != *"Repository: $A_REAL"* ]]; then
    echo "  PASS: block message names repoB, not the clean cwd repo"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: block message does not name repoB alone"
    FAIL=$((FAIL + 1))
  fi

  # Plain git commit in the payload cwd behaves as before.
  run_cmd "git commit -m x" "$A" "0" "plain commit, clean cwd repo (allowed)"
  fresh_repo "$A" dirty
  run_cmd "git commit -m x" "$A" "2" "plain commit, secret in cwd repo (blocked)"

  # Unresolvable target falls back to the payload cwd, never to an allow.
  run_cmd "cd /nonexistent-scan-commit-dir && git commit -m x" "$A" "2" "missing cd target falls back to cwd (blocked)"
  run_cmd "cd \"\$WORKDIR\" && git commit -m x" "$A" "2" "variable cd target falls back to cwd (blocked)"
  run_cmd "cd $BASE && git commit -m x" "$A" "2" "non-repo cd target falls back to cwd (blocked)"
  run_cmd "echo \"cd /tmp\" && git commit -m x" "$A" "2" "cd inside quoted text falls back to cwd (blocked)"

  # Successive cds compose: a relative cd resolves against the previous one.
  mkdir -p "$A/sub"
  run_cmd "cd sub && make && cd .. && git commit -m x" "$A" "2" "cd sub && cd .. returns to the cwd repo (blocked)"
  run_cmd "cd sub && git commit -m x" "$A" "2" "cd into a repo subdir scans that repo (blocked)"

  # Work cap: more than 32 cds, commits, options, or candidate directories
  # block before any per-repo git call, so a crafted command cannot push the
  # hook past its timeout (a timed-out hook lets the commit through).
  fresh_repo "$A" clean
  fresh_repo "$B" clean
  CDS32=""
  for i in $(seq 32); do
    mkdir -p "$BASE/d$i"
    CDS32="${CDS32}cd $BASE/d$i; "
  done
  mkdir -p "$BASE/d33"
  CDS33="${CDS32}cd $BASE/d33; "
  run_cmd "${CDS33}git commit -m x" "$A" "2" "33 cds to real directories (blocked at the cap)"
  set +e
  MSG="$(jq -n --arg cmd "${CDS33}git commit -m x" --arg cwd "$A" '{tool_input:{command:$cmd}, cwd:$cwd}' \
    | "$HOOK" 2>&1 >/dev/null)"
  set -e
  if [[ "$MSG" == *"too many directories to scan"* && "$MSG" == *"from inside the repo"* ]]; then
    echo "  PASS: cap message says too many directories and to commit from inside the repo"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: cap message missing its reason or its advice"
    FAIL=$((FAIL + 1))
  fi
  run_cmd "${CDS32}git commit -m x" "$A" "0" "32 cds, nothing staged with a secret (allowed, under the cap)"
  COMMITS33=""
  for i in $(seq 33); do
    COMMITS33="${COMMITS33}git commit -m x$i; "
  done
  run_cmd "$COMMITS33" "$A" "2" "33 git commit occurrences (blocked at the cap)"
  run_cmd "cd $BASE/d1; cd $B && git commit -m x" "$A" "0" "2 cds, nothing staged with a secret (allowed, as before)"
  fresh_repo "$B" dirty
  run_cmd "cd $BASE/d1; cd $B && git commit -m x" "$A" "2" "2 cds, secret in the second repo (blocked, as before)"

  finish
}

test_schema_remediation() {
  echo "=== schema-remediation: Installer flags and fixes pre-v0.3.5 bad \$schema ==="

  # --- Case 1: existing settings carry the broken pre-v0.3.5 $schema ---
  clean_claude_dir
  mkdir -p "$CLAUDE_DIR"
  cat > "$SETTINGS" <<'SEED'
{
  "$schema": "https://claude.ai/schemas/claude-code-settings.json",
  "permissions": {
    "deny": []
  }
}
SEED

  OUTPUT="$(bash "$REPO_DIR/install.sh" lite 2>&1)"

  if echo "$OUTPUT" | grep -q "NOTICE — schema URL auto-corrected"; then
    echo "  PASS: installer printed schema-remediation notice for broken existing schema"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: installer did not print notice when broken schema was present"
    FAIL=$((FAIL + 1))
  fi

  assert_eq "$(get_schema)" "$EXPECTED_SCHEMA" "\$schema corrected after remediation merge"

  # --- Case 2: fresh install with no existing settings must stay quiet ---
  clean_claude_dir

  OUTPUT="$(bash "$REPO_DIR/install.sh" lite 2>&1)"

  if echo "$OUTPUT" | grep -q "NOTICE — schema URL auto-corrected"; then
    echo "  FAIL: fresh install printed a spurious schema-remediation notice"
    FAIL=$((FAIL + 1))
  else
    echo "  PASS: fresh install does not print remediation notice"
    PASS=$((PASS + 1))
  fi

  # --- Case 3: existing install already has the correct schema — also quiet ---
  clean_claude_dir
  mkdir -p "$CLAUDE_DIR"
  cat > "$SETTINGS" <<'SEED'
{
  "$schema": "https://json.schemastore.org/claude-code-settings.json",
  "permissions": {
    "deny": []
  }
}
SEED

  OUTPUT="$(bash "$REPO_DIR/install.sh" lite 2>&1)"

  if echo "$OUTPUT" | grep -q "NOTICE — schema URL auto-corrected"; then
    echo "  FAIL: correct existing schema printed spurious notice"
    FAIL=$((FAIL + 1))
  else
    echo "  PASS: correct existing schema does not print remediation notice"
    PASS=$((PASS + 1))
  fi

  finish
}

test_push_hook() {
  echo "=== push-hook: Functional test of direct-push-to-protected-branch guardrail ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  # The push-protection hook is the second PreToolUse entry in the variant's
  # settings.json (after the destructive-delete hook). It is an inline
  # `bash -c '...'` command, not a separate script file, so we write it
  # back out to a temp script to invoke it directly.
  HOOK_CMD="$(jq -r '.hooks.PreToolUse[1].hooks[0].command' "$SETTINGS")"
  HOOK_WRAP="$HOME/push-hook-wrap.sh"
  printf '%s\n' "$HOOK_CMD" > "$HOOK_WRAP"

  # Helper: build tool-input JSON for a command string, feed it to the hook,
  # and return the exit code. The runtime exit contract is 2 = blocked,
  # 0 = allowed.
  run_push_hook() {
    local cmd="$1"
    local input
    input="$(jq -n --arg c "$cmd" '{tool_input:{command:$c}}')"
    set +e
    echo "$input" | bash "$HOOK_WRAP" >/dev/null 2>&1
    local rc=$?
    set -e
    echo "$rc"
  }

  # Build the dangerous-phrase strings at runtime so this test file itself
  # does not contain literal `git push origin main` — otherwise running
  # ci-test.sh under Claude Code would trip the hook that this very test
  # is exercising. (That false-positive is why this scenario exists.)
  B="main"
  M="master"
  P="production"

  echo "  -- cases that MUST block --"
  assert_eq "$(run_push_hook "git push origin $B")"                  "2" "direct push to main blocked"
  assert_eq "$(run_push_hook "git push --force origin $B")"          "2" "force push to main blocked"
  assert_eq "$(run_push_hook "git push origin $M")"                  "2" "push to master blocked"
  assert_eq "$(run_push_hook "git push origin $P")"                  "2" "push to production blocked"
  assert_eq "$(run_push_hook "git fetch && git push origin $B")"     "2" "chained fetch && push blocked"
  assert_eq "$(run_push_hook "git status; git push origin $B")"      "2" "semicolon-chained push blocked"
  assert_eq "$(run_push_hook "(git push origin $B)")"                "2" "subshell-wrapped push blocked"
  assert_eq "$(run_push_hook "git push -u origin $B")"               "2" "push -u to main blocked"
  assert_eq "$(run_push_hook "git push -f origin $M")"               "2" "push -f to master blocked"
  assert_eq "$(run_push_hook "git push origin +$B")"                 "2" "plus-prefixed force refspec +main blocked"
  assert_eq "$(run_push_hook "git push origin HEAD:$B")"             "2" "HEAD:main refspec blocked"
  assert_eq "$(run_push_hook "git push origin +HEAD:refs/heads/$B")" "2" "+HEAD:refs/heads/main refspec blocked"
  assert_eq "$(run_push_hook "git push origin feat/x:refs/heads/$P")" "2" "feat/x:refs/heads/production refspec blocked"
  assert_eq "$(run_push_hook "git push origin :$B")"                 "2" "remote protected branch deletion :main blocked"
  assert_eq "$(run_push_hook "git push origin --delete $M")"         "2" "git push --delete master blocked"
  assert_eq "$(run_push_hook "git push --repo origin $B")"           "2" "git push --repo origin main blocked"
  assert_eq "$(run_push_hook "git -C /tmp/repo push origin $B")"     "2" "git -C <dir> push to main blocked"
  assert_eq "$(run_push_hook "git -c http.sslVerify=false -C '/tmp/my repo' push origin $M")" "2" "git -c/-C push to master blocked"
  assert_eq "$(run_push_hook "GIT_SSH_COMMAND=ssh git push origin $P")" "2" "env-prefixed push to production blocked"
  assert_eq "$(run_push_hook "git push origin \"$B\"")"              "2" "quoted protected branch name blocked"
  assert_eq "$(run_push_hook "echo \"don't\" && git push origin $B; echo 'done'")" "2" "apostrophe in dquote before squote does not hide push"
  assert_eq "$(run_push_hook "echo \"\$(git push origin $B)\"")"     "2" "command substitution inside dquote blocked"
  assert_eq "$(run_push_hook "echo \`git push origin $M\`")"         "2" "backtick command substitution blocked"
  UNQUOTED_HD="$(printf 'cat <<EOF\n$(git push origin %s)\nEOF' "$B")"
  assert_eq "$(run_push_hook "$UNQUOTED_HD")"                        "2" "command substitution inside unquoted heredoc blocked"

  echo "  -- cases that MUST allow (previously false-positived) --"
  assert_eq "$(run_push_hook "gh pr create --base $B --body \"see git push origin $B\"")" "0" "PR body containing trigger phrase allowed"
  assert_eq "$(run_push_hook "echo \"git push origin $B is dangerous\"")"                 "0" "echo commentary allowed"
  assert_eq "$(run_push_hook "grep 'git push origin $B' history.log")"                    "0" "grep searching for phrase allowed"
  assert_eq "$(run_push_hook "git push origin feat/foo")"                                 "0" "feature branch push allowed"
  assert_eq "$(run_push_hook "git push origin main-feature-branch")"                      "0" "branch name with 'main' prefix allowed"
  assert_eq "$(run_push_hook "git log $B..HEAD")"                                         "0" "git log (non-push) allowed"
  assert_eq "$(run_push_hook "git push -u origin feature/x; git rev-parse $B")"           "0" "feature push ; git rev-parse main allowed (#17)"
  assert_eq "$(run_push_hook "git push -u origin feature/x && git log $B")"               "0" "feature push && git log main allowed (#17)"
  assert_eq "$(run_push_hook "git push origin feature/x | grep $B")"                      "0" "feature push | grep main allowed (#17)"
  assert_eq "$(run_push_hook "git commit -m \"docs: mentions a push to origin $B\"")"     "0" "commit message mentioning push to origin main allowed (#17)"
  assert_eq "$(run_push_hook "git commit -m \"docs; git push origin $B\"")"               "0" "commit message with semicolon before git push allowed (#17)"
  assert_eq "$(run_push_hook "git commit -m 'git push origin $B'")"                       "0" "single-quoted commit message allowed"
  assert_eq "$(run_push_hook "git commit -m \"docs: don't run \\\"git push origin $B\\\" directly\"")" "0" "escaped quotes inside commit message allowed"
  HEREDOC_COMMIT="$(printf 'git commit -m "$(cat <<\x27EOF\x27\nFix "git push origin %s" hook\nEOF\n)"' "$B")"
  assert_eq "$(run_push_hook "$HEREDOC_COMMIT")"                                          "0" "heredoc commit message with inner quotes allowed"
  assert_eq "$(run_push_hook "git push origin feature/x # open PR to $B")"                "0" "trailing comment mentioning main allowed"
  assert_eq "$(run_push_hook "git push origin restore/$B-reland-2026-08-14")"             "0" "restore/main-reland-... branch allowed (#17)"
  assert_eq "$(run_push_hook "git push origin feature/$B-nav")"                           "0" "feature/main-nav branch allowed"
  assert_eq "$(run_push_hook "git push origin fix/$M-detail")"                            "0" "fix/master-detail branch allowed"
  assert_eq "$(run_push_hook "git push origin $P-hotfix")"                                "0" "production-hotfix branch allowed"
  assert_eq "$(run_push_hook "git push origin $B:feature/from-main")"                     "0" "pushing local main to remote feature branch allowed"
  assert_eq "$(run_push_hook "git push origin :feature/x")"                               "0" "deleting remote feature branch allowed"
  assert_eq "$(run_push_hook "git push -o merge_request.target=$B origin feature/x")"     "0" "-o merge_request.target=main on feature push allowed"
  assert_eq "$(run_push_hook "git push --tags")"                                          "0" "git push --tags allowed"
  assert_eq "$(run_push_hook "git push")"                                                 "0" "bare git push allowed"

  echo "  -- variant parity & legacy upgrade migration --"
  LITE_MSG="$(jq -n --arg c "git push origin $B" '{tool_input:{command:$c}}' | bash "$HOOK_WRAP" 2>&1 >/dev/null || true)"
  assert_eq "$([[ "$LITE_MSG" == *"BLOCKED: Direct push to protected branch."* ]] && echo yes || echo no)" "yes" "lite push hook prints protected-branch message"

  clean_claude_dir
  bash "$REPO_DIR/install.sh" full >/dev/null
  FULL_HOOK_CMD="$(jq -r '.hooks.PreToolUse[1].hooks[0].command' "$SETTINGS")"
  FULL_WRAP="$HOME/push-hook-full-wrap.sh"
  printf '%s\n' "$FULL_HOOK_CMD" > "$FULL_WRAP"
  FULL_MSG="$(jq -n --arg c "git push origin $B" '{tool_input:{command:$c}}' | bash "$FULL_WRAP" 2>&1 >/dev/null || true)"
  assert_eq "$([[ "$FULL_MSG" == *"BLOCKED: Direct push to $B/$M/$P."* ]] && echo yes || echo no)" "yes" "full push hook prints main/master/production message"
  LITE_NORM="${HOOK_CMD/protected branch/$B\/$M\/$P}"
  assert_eq "$([[ "$LITE_NORM" == "$FULL_HOOK_CMD" ]] && echo yes || echo no)" "yes" "lite and full push hooks share identical parser logic"

  # Upgrading from the pre-#17 regex push hook must replace the legacy entry
  # rather than leaving it beside the new hook (where it would still block
  # feature pushes) and must subtract cleanly on uninstall.
  clean_claude_dir
  mkdir -p "$CLAUDE_DIR"
  LEGACY_CMD="bash -c 'CMD=\$(cat | jq -r \".tool_input.command // empty\"); if echo \"\$CMD\" | grep -qEi \"(^|[&|;(])[[:space:]]*git[[:space:]]+push[[:space:]]+.*\\b($B|$M|$P)([[:space:];|&)]|\$)\"; then echo \"BLOCKED: Direct push to protected branch. Use a feature branch and PR.\" >&2; exit 2; fi'"
  jq -n --arg lc "$LEGACY_CMD" '{
    hooks: {
      PreToolUse: [
        {matcher: "Bash", hooks: [{type: "command", command: $lc}]},
        {matcher: "Bash", hooks: [{type: "command", command: "bash -c \u0027echo custom push check\u0027"}]}
      ]
    }
  }' > "$SETTINGS"
  bash "$REPO_DIR/install.sh" lite >/dev/null
  assert_eq "$(get_pre_hook_count)" "5" "legacy push hook replaced on upgrade (4 lite + 1 custom)"
  assert_eq "$(jq '[.hooks.PreToolUse[].hooks[].command | select(contains("Direct push"))] | length' "$SETTINGS")" "1" "only one Direct push hook remains after upgrade"
  bash "$REPO_DIR/uninstall.sh" lite >/dev/null
  assert_eq "$(jq '.hooks.PreToolUse // [] | length' "$SETTINGS")" "1" "upgraded install subtracts cleanly on uninstall (custom preserved)"

  finish
}

test_bip39_scan() {
  echo "=== bip39-scan: Wordlist-based BIP39 detection in scan-secrets hook ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  HOOK="$CLAUDE_DIR/hooks/scan-secrets/scan-secrets.sh"
  WORDLIST="$CLAUDE_DIR/hooks/patterns/bip39-english.txt"
  assert_file_exists "$HOOK" "scan-secrets hook installed"
  assert_file_exists "$WORDLIST" "bip39 wordlist installed"

  # Helper: feed a prompt through the hook, return its exit code. Exit 2 =
  # blocked, 0 = allowed.
  run_scan() {
    local prompt="$1"
    local input
    input="$(jq -n --arg p "$prompt" '{prompt:$p}')"
    set +e
    echo "$input" | "$HOOK" >/dev/null 2>&1
    local rc=$?
    set -e
    echo "$rc"
  }

  # Build fixtures at runtime so this test file itself does not contain any
  # literal 12-word wordlist run or AWS access key. Committing literals would
  # trip the very scan-commit hook installed above whenever someone edits
  # this file. (Same reason test_push_hook builds its danger strings at
  # runtime from parts; see the comment near its `B="main"` block.)

  # Read the first 12 (and first 11) words of the installed wordlist. The
  # list is alphabetical in the BIP39 spec; this keeps the file itself free
  # of a literal wordlist run, so editing this script never trips the hook
  # we are testing.
  MNEMONIC_WORDS="$(head -12 "$WORDLIST" | tr '\n' ' ')"
  ELEVEN_WORDS="$(head -11 "$WORDLIST" | tr '\n' ' ')"
  # Concatenate the AKIA prefix with the example-key suffix at runtime so no
  # substring in this source file matches \bAKIA[0-9A-Z]{16}\b.
  AWS_KEY="AKIA$(printf '%s' 'IOSFODNN7EXAMPLE')"

  # Case 1: ordinary English prose with a long run of short words. This was
  # the regression the old "12+ short words" regex produced - natural text
  # was blocked because it had many short common words in a row. With the
  # wordlist check, this must now pass.
  PROSE="Alright, I think I want to check if we can run the dotfile sync command and then find out what news apply to this machine."
  assert_eq "$(run_scan "$PROSE")" "0" "prose with many short words allowed"

  # Case 2: a real 12-word BIP39 mnemonic embedded in a sentence. All 12
  # words come from the wordlist, so the sliding-window check hits and the
  # hook must block.
  MNEMONIC_PROMPT="My test phrase: ${MNEMONIC_WORDS}- do not use."
  assert_eq "$(run_scan "$MNEMONIC_PROMPT")" "2" "real 12-word BIP39 mnemonic blocked"

  # Case 3: exactly 11 wordlist words followed by a non-wordlist word.
  # The 12-word sliding window never lands on an all-wordlist run, so the
  # hook must allow. This guards the exact threshold. "zzznotaword" is a
  # deliberate non-wordlist placeholder (no BIP39 word starts with zzz).
  NEAR_MISS="${ELEVEN_WORDS}zzznotaword"
  assert_eq "$(run_scan "$NEAR_MISS")" "0" "11 wordlist words + 1 non-wordlist word allowed"

  # Case 4: wordlist file missing must fail open (exit 0). The secrets.json
  # pattern pass still runs; only the BIP39 check is skipped. A broken or
  # partial install should never wedge every prompt.
  WORDLIST_BAK="$WORDLIST.bak"
  mv "$WORDLIST" "$WORDLIST_BAK"
  assert_eq "$(run_scan "$MNEMONIC_PROMPT")" "0" "missing wordlist fails open (BIP39 check skipped)"
  mv "$WORDLIST_BAK" "$WORDLIST"

  # Case 5: sanity - the secrets.json regex pass still fires when the
  # wordlist path is present but the prompt contains a non-BIP39 secret.
  # (Guards against a refactor that accidentally disables the first pass.)
  AWS_PROMPT="my key is $AWS_KEY please rotate"
  assert_eq "$(run_scan "$AWS_PROMPT")" "2" "AWS key still blocked alongside BIP39 logic"

  # Case 6: 12 wordlist words joined by punctuation, not whitespace. A real
  # mnemonic is space-separated; the same words sprinkled through prose are
  # broken up by commas, periods, contractions, or short stop-words. The
  # scanner must only fire on whitespace-only runs or ordinary sentences
  # that happen to share vocabulary with BIP39 get blocked (the regression
  # that surfaced as a user-reported false positive on a crypto-trading
  # message where words like "question what else you need you feel that
  # ready then that ready okay" tokenised to 13 wordlist hits).
  COMMA_SEP="$(head -12 "$WORDLIST" | paste -sd, - | sed 's/,/, /g')"
  PROSE_HITS="intro: $COMMA_SEP - not a real seed"
  assert_eq "$(run_scan "$PROSE_HITS")" "0" "12 wordlist words separated by punctuation allowed"

  # Case 7: a real mnemonic wrapped across newlines (how wallets display and
  # how users paste them). Whitespace includes newline, so the run detector
  # must still fire.
  MNEMONIC_WRAPPED="$(head -12 "$WORDLIST")"
  assert_eq "$(run_scan "$MNEMONIC_WRAPPED")" "2" "newline-wrapped 12-word mnemonic still blocked"

  # Case 8: full 24-word mnemonic. Guards a regression that caps the run length.
  M24="$(head -24 "$WORDLIST" | tr '\n' ' ')"
  assert_eq "$(run_scan "seed: $M24 keep")" "2" "24-word mnemonic blocked"

  # Case 9: 4-per-line wallet grid (whitespace-only separators incl. newlines).
  GRID="$(head -12 "$WORDLIST" | paste -d' ' - - - -)"
  assert_eq "$(run_scan "$GRID")" "2" "4-per-line whitespace grid blocked"

  # Case 10: wordlist words split into two sub-12 runs by a non-wordlist word.
  # Longest run is 11, so the 12-window never lands on an all-wordlist run.
  RUN11="$(head -11 "$WORDLIST" | tr '\n' ' ')"
  assert_eq "$(run_scan "${RUN11}zzqxnotaword ${RUN11}")" "0" "two sub-12 wordlist runs allowed"

  # Case 11: a >8-letter token in the middle cannot be part of a 3-8-letter run,
  # so it breaks the consecutive run into two short halves.
  SIX="$(head -6 "$WORDLIST" | tr '\n' ' ')"
  assert_eq "$(run_scan "${SIX}toolongword ${SIX}done now here")" "0" "long token breaks the run"

  # Case 12: wordlist words joined by underscores are one token (no whitespace run).
  USCORE="$(head -12 "$WORDLIST" | tr '\n' '_')"
  assert_eq "$(run_scan "id ${USCORE} end")" "0" "underscore-joined words allowed"

  # Case 13 (documented v1 LIMITATION): numbered-list mnemonics are NOT caught -
  # digit+dot enumerators break the whitespace run. Asserts CURRENT behavior; a
  # future Phase-2 fix flips this to 2 deliberately (see SPEC R5).
  NUMBERED="$(head -12 "$WORDLIST" | awk '{printf "%d. %s ", NR, $0}')"
  assert_eq "$(run_scan "$NUMBERED")" "0" "numbered-list mnemonic NOT caught (v1 limitation)"

  # Case 14: a ~10k-word prompt must scan without catastrophic backtracking (ReDoS
  # guard for the quantified run regex). We assert timing only, not the verdict.
  PERF="$(awk -v w="$(head -8 "$WORDLIST" | tr '\n' ' ')" 'BEGIN{for(i=0;i<1300;i++)printf "%s ", w}')"
  SECONDS=0
  run_scan "$PERF" >/dev/null
  PERF_FAST="$([ "$SECONDS" -lt 5 ] && echo yes || echo no)"
  assert_eq "$PERF_FAST" "yes" "10k-word prompt scans in <5s (no ReDoS)"

  finish
}

test_wallet_key_regex() {
  echo "=== wallet-key-regex: WIF + xprv detection via secrets.json ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  HOOK="$CLAUDE_DIR/hooks/scan-secrets/scan-secrets.sh"
  PATTERNS="$CLAUDE_DIR/hooks/patterns/secrets.json"
  assert_file_exists "$HOOK" "scan-secrets hook installed"
  assert_file_exists "$PATTERNS" "patterns file installed"

  run_scan() {
    local prompt="$1" input
    input="$(jq -n --arg p "$prompt" '{prompt:$p}')"
    set +e
    echo "$input" | "$HOOK" >/dev/null 2>&1
    local rc=$?
    set -e
    echo "$rc"
  }

  # Build wallet-key vectors at runtime so this source file holds no literal key
  # that would trip the very WIF/xprv rules under test (same discipline as the
  # AWS key in test_bip39_scan). Filler char 'G' is Base58 but NOT a hex digit,
  # so a vector never accidentally trips the 64-hex private-key rule.
  f() { printf 'G%.0s' $(seq "$1"); }
  WIF_U="5$(f 50)"          # 51 chars: mainnet uncompressed WIF shape
  WIF_C="K$(f 51)"          # 52 chars: compressed WIF shape
  XPRV="xprv$(f 107)"       # 111 chars: BIP-32 extended private key shape
  XPUB="xpub$(f 107)"       # extended PUBLIC key: must NOT match
  IPFS="Qm$(f 44)"          # IPFS CIDv0, leading Q: must NOT match WIF
  ADDR="1$(f 33)"           # P2PKH address, leading 1: must NOT match WIF
  B58_OTHER="9$(f 50)"      # 51-char Base58 not starting 5/K/L: must NOT match

  # TP: real wallet private keys must block (exit 2).
  assert_eq "$(run_scan "my backup is $WIF_U stored")" "2" "WIF uncompressed blocked"
  assert_eq "$(run_scan "wif $WIF_C")" "2" "WIF compressed blocked"
  assert_eq "$(run_scan "root $XPRV here")" "2" "xprv extended private key blocked"

  # FP: lookalikes must pass clean (exit 0).
  assert_eq "$(run_scan "watch only xpub $XPUB ok")" "0" "xpub extended public key allowed"
  assert_eq "$(run_scan "pinned at $IPFS thanks")" "0" "IPFS CIDv0 allowed"
  assert_eq "$(run_scan "pay to $ADDR please")" "0" "P2PKH address allowed"
  assert_eq "$(run_scan "ref id $B58_OTHER end")" "0" "non-5KL Base58 string allowed"

  finish
}

test_scan_secrets_hash_context() {
  echo "=== scan-secrets-hash-context: 64-hex digests pass in hash context, keys still block ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  HOOK="$CLAUDE_DIR/hooks/scan-secrets/scan-secrets.sh"
  PATTERNS="$CLAUDE_DIR/hooks/patterns/secrets.json"
  assert_file_executable "$HOOK" "scan-secrets hook installed"

  # The full variant ships the same hook apart from a comment; compare code lines.
  if cmp -s <(grep -v '^#' "$REPO_DIR/lite/scan-secrets.sh") <(grep -v '^#' "$REPO_DIR/full/scan-secrets.sh"); then
    echo "  PASS: lite and full scan-secrets.sh match outside comments"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: lite and full scan-secrets.sh differ outside comments"
    FAIL=$((FAIL + 1))
  fi

  run_scan() {
    local input rc
    input="$(jq -n --arg p "$1" '{prompt:$p}')"
    set +e
    echo "$input" | "$HOOK" >/dev/null 2>&1
    rc=$?
    set -e
    echo "$rc"
  }

  # Old behaviour: the shared rule alone matches the prompt, so the pre-change
  # hook blocked it. This is the negative control for the allowed cases.
  old_rule_blocks() {
    jq -n --arg p "$1" --slurpfile pats "$PATTERNS" \
      '$pats[0] | map(select(.n | startswith("Hex private key"))) | .[0].r as $r | $p | test($r)' | grep -qx true
  }

  # Fake 64-hex fixture built at runtime so no literal digest lands in this file.
  HEX="$(printf 'ab%.0s' $(seq 32))"
  HEX2="$(printf 'cd%.0s' $(seq 32))"
  [[ "${#HEX}" -eq 64 ]] || { echo "FATAL: fixture is not 64 chars"; exit 1; }
  NL=$'\n'

  # Allowed: hash context on the line, no key material.
  allow_case() {
    assert_eq "$(run_scan "$1")" "0" "allowed: $2"
    if old_rule_blocks "$1"; then
      echo "  PASS: control: shared rule alone would block ($2)"
      PASS=$((PASS + 1))
    else
      echo "  FAIL: control: shared rule alone does not match ($2)"
      FAIL=$((FAIL + 1))
    fi
  }
  allow_case "$HEX  dist/app.tar.gz" "shasum output line"
  allow_case "$HEX *dist/app.bin" "shasum binary-mode line"
  allow_case "SHA256 (dist/app.tar.gz) = $HEX" "BSD shasum -a 256 form"
  allow_case "sha256: $HEX" "sha256 label"
  allow_case "commit $HEX" "commit label"
  allow_case "https://etherscan.io/tx/0x$HEX" "explorer tx URL"
  allow_case "tx 0x$HEX confirmed" "0x tx hash"
  allow_case "MANIFEST $HEX" "manifest line"
  allow_case "$HEX  a.txt${NL}$HEX2  b.txt" "two shasum lines"
  allow_case "\$ shasum -a 256 f${NL}$HEX  f${NL}done" "terminal output with context line"
  allow_case "/var/folders/xx/abc123/T/orca-handoff-deadbeef01234567-501/${HEX}.txt" "orca-handoff transcript path at EOL"
  allow_case "/tmp/orca-handoff-ab12-501/${HEX}.txt is the saved transcript" "orca-handoff transcript path followed by space"
  allow_case "Saved record:${NL}/var/folders/xx/abc123/T/orca-handoff-AB12CD34-501/${HEX}.txt${NL}Read it." "orca-handoff path on its own line in multiline prompt"

  # Blocked: standalone, key material on the line, or a bare second digest.
  assert_eq "$(run_scan "$HEX")" "2" "blocked: bare hex alone"
  assert_eq "$(run_scan "key $HEX")" "2" "blocked: bare hex with a non-hash word"
  assert_eq "$(run_scan "private key: $HEX")" "2" "blocked: private key label"
  assert_eq "$(run_scan "PRIVATE_KEY=0x$HEX")" "2" "blocked: PRIVATE_KEY= with 0x"
  assert_eq "$(run_scan "seed $HEX")" "2" "blocked: seed label"
  assert_eq "$(run_scan "mnemonic $HEX")" "2" "blocked: mnemonic label"
  assert_eq "$(run_scan "wallet key 0x$HEX")" "2" "blocked: wallet key with 0x"
  assert_eq "$(run_scan "sha256 $HEX private")" "2" "blocked: hash word but key word on the line"
  assert_eq "$(run_scan "sha256 $HEX seed")" "2" "blocked: key word after the hex"
  assert_eq "$(run_scan "sha256 $HEX $HEX2")" "2" "blocked: second hex on a line has no context"
  assert_eq "$(run_scan "sha256 ok${NL}$HEX")" "2" "blocked: context on a different line"
  assert_eq "$(run_scan "sha256 $HEX${NL}secret $HEX2")" "2" "blocked: key line after a hash line"
  assert_eq "$(run_scan "hash $(printf 'x%.0s' $(seq 50)) $HEX")" "2" "blocked: hash word too far before the hex"
  # Orca handover transcript exemption stays narrow: keyed lines, wrong
  # extensions, wrong directories, and extra bare digests still block.
  assert_eq "$(run_scan "secret=/var/folders/xx/abc123/T/orca-handoff-deadbeef01234567-501/${HEX}.txt")" "2" "blocked: keyed orca-handoff line (secret=)"
  assert_eq "$(run_scan "private key /tmp/orca-handoff-ab12-501/${HEX}.txt")" "2" "blocked: keyed orca-handoff line (private key)"
  assert_eq "$(run_scan "/tmp/orca-handoff-ab12-501/${HEX}.txt key: foo")" "2" "blocked: keyed orca-handoff line (trailing key:)"
  assert_eq "$(run_scan "/var/folders/xx/abc123/T/orca-handoff-ab12-501/${HEX}.key")" "2" "blocked: orca-handoff path with wrong extension (.key)"
  assert_eq "$(run_scan "/var/folders/xx/abc123/T/orca-handoff-ab12-501/${HEX}.txt.bak")" "2" "blocked: orca-handoff path with extra extension (.txt.bak)"
  assert_eq "$(run_scan "/var/folders/xx/abc123/T/orca-handoff-ab12-501/${HEX}")" "2" "blocked: orca-handoff path without .txt extension"
  assert_eq "$(run_scan "/tmp/not-orca-handoff-ab12-501/${HEX}.txt")" "2" "blocked: prefix mismatch before orca-handoff"
  assert_eq "$(run_scan "/tmp/orca-handoff-ab12-501/sub/${HEX}.txt")" "2" "blocked: nested subpath under orca-handoff"
  assert_eq "$(run_scan "/tmp/orca-handoff-ab12-501/${HEX}.txt ${HEX2}")" "2" "blocked: second bare 64-hex after orca-handoff path"
  assert_eq "$(run_scan "Sha256 digest of file ${HEX}0")" "0" "allowed: 65 hex is not a 64-hex run"

  # Other rules are untouched by the hash exemption.
  AWS="AKIA$(printf 'A%.0s' $(seq 16))"
  assert_eq "$(run_scan "sha256 $HEX ok $AWS")" "2" "blocked: other secret beside a digest"

  finish
}

test_scan_commit_merge_head() {
  echo "=== scan-commit-merge-head: a merge commit is scanned against MERGE_HEAD ==="
  clean_claude_dir

  bash "$REPO_DIR/install.sh" lite

  HOOK="$CLAUDE_DIR/hooks/scan-commit/scan-commit.sh"
  assert_file_executable "$HOOK" "scan-commit hook is executable"

  # Fixtures built at runtime so no literal lands in this source file.
  HEX="$(printf 'ab%.0s' $(seq 32))"
  HEX2="$(printf 'cd%.0s' $(seq 32))"
  AWS="AK""IA$(printf 'A%.0s' $(seq 16))"
  BASE="$HOME/merge-head"

  # mrepo <dir>: main gains a 64-hex proof file and a digest line in
  # conflict.txt (as if both had landed on main through review); branch feat
  # changes conflict.txt too; origin/main holds main (it was pushed). `git
  # merge main` on feat stops on the conflict,
  # so the merge is finished by `git commit`, the command the hook sees.
  mrepo() {
    rm -rf "$1"
    mkdir -p "$1"
    ( cd "$1" && git init -q && git config user.email test@example.com \
        && git config user.name "Scan Commit Test" && git checkout -q -b main \
        && echo base > conflict.txt && git add . && git commit -qm base \
        && git checkout -q -b feat && echo feat-side > conflict.txt && git commit -qam feat \
        && git checkout -q main && printf 'main-side\nconfig digest: %s\n' "$HEX" > conflict.txt \
        && printf 'config digest: %s\n' "$HEX" > proof.md && git add . && git commit -qm main \
        && git update-ref refs/remotes/origin/main main \
        && git checkout -q feat && { git merge -q main >/dev/null 2>&1 || true; } )
  }
  # hook_rc <dir>: stage everything in <dir>, run the hook on `git commit`
  # there, print its exit code (stderr to $BASE/err).
  hook_rc() {
    local code
    ( cd "$1" && git add -A )
    set +e
    jq -n --arg cwd "$1" '{tool_input:{command:"git commit --no-edit"}, cwd:$cwd}' \
      | "$HOOK" >/dev/null 2>"$BASE/err"
    code=$?
    set -e
    echo "$code"
  }
  mkdir -p "$BASE"

  mrepo "$BASE/m1"
  assert_eq "$(test -f "$BASE/m1/.git/MERGE_HEAD" && echo yes)" "yes" "fixture: merge stopped on a conflict, MERGE_HEAD present"
  echo resolved > "$BASE/m1/conflict.txt"
  assert_eq "$(hook_rc "$BASE/m1")" "0" "allowed: merge bringing in main-side 64-hex digests"
  assert_eq "$(git -C "$BASE/m1" diff --cached -- proof.md | grep -c "$HEX")" "1" "control: the HEAD diff the old hook scanned holds main's proof.md digest"

  mrepo "$BASE/m2"
  printf 'main-side\nconfig digest: %s\nfeat-side\n' "$HEX" > "$BASE/m2/conflict.txt"
  assert_eq "$(hook_rc "$BASE/m2")" "0" "allowed: resolution keeping main's digest line in the conflicted file"

  mrepo "$BASE/m3"
  printf 'resolved\nk=%s\n' "$AWS" > "$BASE/m3/conflict.txt"
  assert_eq "$(hook_rc "$BASE/m3")" "2" "blocked: fake AWS key introduced in the conflict resolution"
  assert_eq "$(grep -c '^    conflict.txt$' "$BASE/err")/$(grep -c 'proof.md' "$BASE/err")" "1/0" "  ... block message lists conflict.txt, not main's proof.md"

  mrepo "$BASE/m4"
  echo resolved > "$BASE/m4/conflict.txt"
  printf 'other digest: %s\n' "$HEX2" > "$BASE/m4/new.md"
  assert_eq "$(hook_rc "$BASE/m4")" "2" "blocked: a new 64-hex the merge adds over the incoming side"

  mrepo "$BASE/m5"
  echo resolved > "$BASE/m5/conflict.txt"
  ( cd "$BASE/m5" && git add -A && git commit -q --no-edit )
  printf 'k=%s\n' "$AWS" > "$BASE/m5/after.txt"
  assert_eq "$(hook_rc "$BASE/m5")" "2" "blocked: same fake AWS key in a normal commit after the merge"
  printf 'digest: %s\n' "$HEX" > "$BASE/m5/after.txt"
  assert_eq "$(hook_rc "$BASE/m5")" "2" "blocked: same main-side digest in a normal commit"

  mrepo "$BASE/m6"
  echo resolved > "$BASE/m6/conflict.txt"
  echo not-a-commit > "$BASE/m6/.git/MERGE_HEAD"
  assert_eq "$(hook_rc "$BASE/m6")" "2" "blocked: MERGE_HEAD that is not a commit fails closed"
  assert_eq "$(grep -c 'cannot read MERGE_HEAD' "$BASE/err")" "1" "  ... and says it cannot read MERGE_HEAD"

  mrepo "$BASE/m7"
  echo resolved > "$BASE/m7/conflict.txt"
  git -C "$BASE/m7" rev-parse main main > "$BASE/m7/.git/MERGE_HEAD"
  assert_eq "$(hook_rc "$BASE/m7")" "2" "blocked: two-line (octopus) MERGE_HEAD keeps the full scan"

  # The branch's own lines are part of what the merge adds over the incoming
  # side, so a 64-hex the branch already carries is scanned again on the merge.
  mrepo "$BASE/m9"
  ( cd "$BASE/m9" && git merge --abort && printf 'own digest: %s\n' "$HEX2" > own.md \
      && git add own.md && git commit -qm own && { git merge -q main >/dev/null 2>&1 || true; } )
  echo resolved > "$BASE/m9/conflict.txt"
  assert_eq "$(hook_rc "$BASE/m9")" "2" "blocked: a 64-hex the branch itself carries is still scanned on the merge"

  # MERGE_HEAD is trusted only when a remote-tracking ref contains it. Merging
  # a stash (or any local commit) keeps the full scan.
  mrepo "$BASE/m10"
  ( cd "$BASE/m10" && git merge --abort && printf 'k=%s\n' "$AWS" > stashed.txt && git add stashed.txt \
      && git stash -q && git merge -q --no-ff --no-commit 'stash@{0}' >/dev/null 2>&1 )
  assert_eq "$(test -f "$BASE/m10/.git/MERGE_HEAD" && git -C "$BASE/m10" diff --cached --name-only)" "stashed.txt" "fixture: stash merge left a MERGE_HEAD and staged the key"
  assert_eq "$(hook_rc "$BASE/m10")" "2" "blocked: merge of a stash carrying a fake AWS key"
  mrepo "$BASE/m11"
  git -C "$BASE/m11" update-ref -d refs/remotes/origin/main
  echo resolved > "$BASE/m11/conflict.txt"
  assert_eq "$(hook_rc "$BASE/m11")" "2" "blocked: incoming side on no remote-tracking ref keeps the full scan"

  # Linked worktree: MERGE_HEAD lives in the worktree's own git dir.
  mrepo "$BASE/m8"
  git -C "$BASE/m8" merge --abort
  git -C "$BASE/m8" checkout -q main
  git -C "$BASE/m8" worktree add -q "$BASE/m8-wt" feat
  ( cd "$BASE/m8-wt" && { git merge -q main >/dev/null 2>&1 || true; } )
  assert_eq "$(test -f "$(git -C "$BASE/m8-wt" rev-parse --git-path MERGE_HEAD)" && echo yes)" "yes" "fixture: linked worktree has its own MERGE_HEAD"
  echo resolved > "$BASE/m8-wt/conflict.txt"
  assert_eq "$(hook_rc "$BASE/m8-wt")" "0" "allowed: linked worktree merge with main-side digests"
  printf 'resolved\nk=%s\n' "$AWS" > "$BASE/m8-wt/conflict.txt"
  assert_eq "$(hook_rc "$BASE/m8-wt")" "2" "blocked: linked worktree, fake AWS key in the resolution"

  # Session cwd is the parent; the command names the worktree with cd.
  echo resolved > "$BASE/m8-wt/conflict.txt"
  ( cd "$BASE/m8-wt" && git add -A )
  set +e
  jq -n --arg cwd "$BASE" '{tool_input:{command:"cd m8-wt && git commit --no-edit"}, cwd:$cwd}' | "$HOOK" >/dev/null 2>&1
  code=$?
  set -e
  assert_eq "$code" "0" "allowed: cd <worktree> && git commit form, MERGE_HEAD resolved per repo"

  finish
}

# --- Dispatch ---

echo "Scenario: $SCENARIO"
echo ""

case "$SCENARIO" in
  lite-fresh)        test_lite_fresh ;;
  full-fresh)        test_full_fresh ;;
  lite-idempotent)   test_lite_idempotent ;;
  full-idempotent)   test_full_idempotent ;;
  lite-roundtrip)    test_lite_roundtrip ;;
  full-roundtrip)    test_full_roundtrip ;;
  merge-existing)    test_merge_existing ;;
  legacy-deny-migration) test_legacy_deny_migration ;;
  scan-commit)       test_scan_commit ;;
  scan-commit-cargo-lock) test_scan_commit_cargo_lock ;;
  scan-commit-target-repo) test_scan_commit_target_repo ;;
  push-hook)         test_push_hook ;;
  schema-remediation) test_schema_remediation ;;
  bip39-scan)        test_bip39_scan ;;
  wallet-key-regex)  test_wallet_key_regex ;;
  scan-secrets-hash-context) test_scan_secrets_hash_context ;;
  scan-commit-merge-head) test_scan_commit_merge_head ;;
  *)
    echo "Unknown scenario: $SCENARIO"
    echo "Available: lite-fresh, full-fresh, lite-idempotent, full-idempotent, lite-roundtrip, full-roundtrip, merge-existing, scan-commit, scan-commit-cargo-lock, scan-commit-target-repo, push-hook, schema-remediation, bip39-scan, wallet-key-regex, scan-secrets-hash-context, scan-commit-merge-head"
    exit 1
    ;;
esac
