#!/usr/bin/env bash
# tests/run.sh — Shell tests for persona-deploy-jocelyn.
#
# Tests run in a temp dir, no network required, no writes outside temp dir.
# Must be run from the repo root OR the tests/ directory.

set -euo pipefail

PASS=0
FAIL=0
TMPDIR_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_ROOT"' EXIT

# ── Resolve repo root ────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
DEPLOY="$REPO_ROOT/deploy.sh"
ROLLBACK="$REPO_ROOT/rollback.sh"
FIXTURE="$SCRIPT_DIR/fixture.brain.toml"

# ── Helpers ──────────────────────────────────────────────────────────────────────
pass() { echo "  PASS: $1"; ((PASS++)) || true; }
fail() { echo "  FAIL: $1"; ((FAIL++)) || true; }

assert_contains() {
    local desc="$1" haystack="$2" needle="$3"
    if echo "$haystack" | grep -qF -- "$needle"; then
        pass "$desc"
    else
        fail "$desc (expected: '$needle')"
        echo "    Got: $haystack" | head -5
    fi
}

assert_exit_zero() {
    local desc="$1" exit_code="$2"
    if [[ "$exit_code" -eq 0 ]]; then
        pass "$desc"
    else
        fail "$desc (expected exit 0, got $exit_code)"
    fi
}

assert_exit_nonzero() {
    local desc="$1" exit_code="$2"
    if [[ "$exit_code" -ne 0 ]]; then
        pass "$desc"
    else
        fail "$desc (expected non-zero exit, got 0)"
    fi
}

fresh_fixture() {
    local tmpdir="$1"
    cp "$FIXTURE" "$tmpdir/brain.toml"
    echo "$tmpdir/brain.toml"
}

# ── Test 1: --help prints expected flags ─────────────────────────────────────────
echo ""
echo "=== Test 1: --help output ==="
HELP_OUT="$("$DEPLOY" --help 2>&1 || true)"
assert_contains "--help includes --self-name"   "$HELP_OUT" "--self-name"
assert_contains "--help includes --redline"      "$HELP_OUT" "--redline"
assert_contains "--help includes --dry-run"      "$HELP_OUT" "--dry-run"
assert_contains "--help includes --execute"      "$HELP_OUT" "--execute"
assert_contains "--help includes --allow-principal-name" "$HELP_OUT" "--allow-principal-name"

# ── Test 2: dry-run writes nothing ──────────────────────────────────────────────
echo ""
echo "=== Test 2: dry-run writes nothing ==="
T2="$TMPDIR_ROOT/t2"
mkdir -p "$T2"
CFG2="$(fresh_fixture "$T2")"
BEFORE_MD5="$(md5sum "$CFG2" | awk '{print $1}')"

OUTPUT2="$("$DEPLOY" --self-name Clara --dry-run --config "$CFG2" 2>&1)"
EXIT2=$?

AFTER_MD5="$(md5sum "$CFG2" | awk '{print $1}')"
assert_exit_zero "dry-run exits 0" "$EXIT2"
if [[ "$BEFORE_MD5" == "$AFTER_MD5" ]]; then
    pass "dry-run: config file unchanged"
else
    fail "dry-run: config file was modified!"
fi
assert_contains "dry-run prints DRY RUN" "$OUTPUT2" "DRY RUN"

# ── Test 3: --execute produces non-empty forbidden_terms and active redline ──────
echo ""
echo "=== Test 3: --execute on fixture produces safety fields ==="
T3="$TMPDIR_ROOT/t3"
mkdir -p "$T3"
CFG3="$(fresh_fixture "$T3")"
# Set state dir to temp so backups go there
export XDG_DATA_HOME="$T3/data"
mkdir -p "$XDG_DATA_HOME/persona-deploy-jocelyn"

OUTPUT3="$("$DEPLOY" --self-name Clara --execute --config "$CFG3" --no-restart 2>&1)"
EXIT3=$?

assert_exit_zero "--execute exits 0" "$EXIT3"

# Check forbidden_terms is non-empty (the profile injects them)
CONTENT3="$(cat "$CFG3")"
if echo "$CONTENT3" | grep -q 'forbidden_terms.*\[.*"'; then
    pass "--execute: forbidden_terms is non-empty"
else
    fail "--execute: forbidden_terms is empty or missing"
    echo "Config content:"
    echo "$CONTENT3" | grep -i forbidden || echo "(not found)"
fi

# Check redline is present and is SafePhrase action
if echo "$CONTENT3" | grep -q 'redline'; then
    pass "--execute: redline key present"
else
    fail "--execute: redline key missing"
fi

if echo "$CONTENT3" | grep -q 'safe_phrase'; then
    pass "--execute: redline is SafePhrase"
else
    fail "--execute: redline does not contain safe_phrase"
fi

# ── Test 4: self_name and redline correctness ────────────────────────────────────
echo ""
echo "=== Test 4: self_name and redline values after --execute ==="
CONTENT4="$CONTENT3"

if echo "$CONTENT4" | grep -q 'self_name = "Clara"'; then
    pass "self_name = Clara"
else
    fail "self_name != Clara"
    echo "$CONTENT4" | grep self_name || echo "(not found)"
fi

if echo "$CONTENT4" | grep -q 'action = "safe_phrase"'; then
    pass 'redline action = "safe_phrase"'
else
    fail 'redline action != "safe_phrase"'
    echo "$CONTENT4" | grep -A2 redline || echo "(not found)"
fi

# ── Test 5: principal-name guard ─────────────────────────────────────────────────
echo ""
echo "=== Test 5: principal-name guard ==="
T5="$TMPDIR_ROOT/t5"
mkdir -p "$T5"
CFG5="$(fresh_fixture "$T5")"
export XDG_DATA_HOME="$T5/data"
mkdir -p "$XDG_DATA_HOME/persona-deploy-jocelyn"

# Should refuse without --allow-principal-name
OUTPUT5="$("$DEPLOY" --self-name jocelyn --execute --config "$CFG5" --no-restart 2>&1)" && EXIT5=0 || EXIT5=$?
assert_exit_nonzero "jocelyn without --allow-principal-name: non-zero exit" "$EXIT5"
assert_contains "jocelyn without --allow-principal-name: prints explanation" "$OUTPUT5" "principal"

# Should succeed with --allow-principal-name
OUTPUT5B="$("$DEPLOY" --self-name jocelyn --execute --config "$CFG5" --no-restart --allow-principal-name 2>&1)"
EXIT5B=$?
assert_exit_zero "jocelyn with --allow-principal-name: exits 0" "$EXIT5B"

# ── Test 6: rollback restores byte-for-byte ──────────────────────────────────────
echo ""
echo "=== Test 6: rollback restores byte-for-byte ==="
T6="$TMPDIR_ROOT/t6"
mkdir -p "$T6"
CFG6="$(fresh_fixture "$T6")"
export XDG_DATA_HOME="$T6/data"
mkdir -p "$XDG_DATA_HOME/persona-deploy-jocelyn"

ORIGINAL_MD5="$(md5sum "$CFG6" | awk '{print $1}')"
"$DEPLOY" --self-name Clara --execute --config "$CFG6" --no-restart >/dev/null 2>&1
AFTER_DEPLOY_MD5="$(md5sum "$CFG6" | awk '{print $1}')"

if [[ "$ORIGINAL_MD5" != "$AFTER_DEPLOY_MD5" ]]; then
    pass "deploy changed the config (precondition for rollback test)"
else
    fail "deploy did not change the config (rollback test precondition failed)"
fi

"$ROLLBACK" --config "$CFG6" --no-restart >/dev/null 2>&1
AFTER_ROLLBACK_MD5="$(md5sum "$CFG6" | awk '{print $1}')"

if [[ "$ORIGINAL_MD5" == "$AFTER_ROLLBACK_MD5" ]]; then
    pass "rollback restores config byte-for-byte"
else
    fail "rollback: config differs from original"
fi

# ── Test 7: idempotency ───────────────────────────────────────────────────────────
echo ""
echo "=== Test 7: idempotency (two deploys yield identical file) ==="
T7="$TMPDIR_ROOT/t7"
mkdir -p "$T7"
CFG7="$(fresh_fixture "$T7")"
export XDG_DATA_HOME="$T7/data"
mkdir -p "$XDG_DATA_HOME/persona-deploy-jocelyn"

"$DEPLOY" --self-name Clara --execute --config "$CFG7" --no-restart >/dev/null 2>&1
MD5_RUN1="$(md5sum "$CFG7" | awk '{print $1}')"

"$DEPLOY" --self-name Clara --execute --config "$CFG7" --no-restart >/dev/null 2>&1
MD5_RUN2="$(md5sum "$CFG7" | awk '{print $1}')"

if [[ "$MD5_RUN1" == "$MD5_RUN2" ]]; then
    pass "idempotent: two deploys yield identical file"
else
    fail "not idempotent: two deploys differ"
fi

# ── Summary ───────────────────────────────────────────────────────────────────────
echo ""
echo "=================================================="
echo "Results: $PASS passed, $FAIL failed"
echo "=================================================="

[[ "$FAIL" -eq 0 ]] || exit 1
