#!/usr/bin/env bash
# deploy.sh — Idempotent installer for the Jocelyn elder persona on wintermute.
#
# Default mode (no --execute) is a DRY RUN: prints the would-be diff and exits 0.
# Pass --execute to actually write brain.toml.
#
# Usage: deploy.sh --self-name <NAME> [options]
#
# Options:
#   --self-name <NAME>       Required. Name the assistant answers to.
#   --wake-word <PHRASE>     Voice wake phrase (default: "hey <name lowercased>").
#   --redline <phrase|off>   Redline enforcement phrase or "off" (default: safe-phrase).
#   --dry-run                Default. Print diff, write nothing.
#   --execute                Actually write brain.toml and restart wm-brain.
#   --no-restart             Skip wm-brain restart after writing config.
#   --allow-principal-name   Allow --self-name to equal "jocelyn" (discouraged).
#   --config <path>          Override brain.toml path (for testing).
#   -h, --help               Print this help and exit.

set -euo pipefail

# ── Defaults ────────────────────────────────────────────────────────────────────
SELF_NAME=""
WAKE_WORD=""
REDLINE="Let me rephrase that."  # non-empty = SafePhrase; "off" = Off
DRY_RUN=1
NO_RESTART=0
ALLOW_PRINCIPAL_NAME=0
CONFIG_OVERRIDE=""

STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/persona-deploy-jocelyn"
DEFAULT_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/wintermute/brain.toml"

# ── Helpers ──────────────────────────────────────────────────────────────────────
die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo "[deploy] $*"; }

usage() {
    cat <<'EOF'
deploy.sh — Idempotent installer for the Jocelyn elder persona on wintermute.

USAGE:
    deploy.sh --self-name <NAME> [options]

OPTIONS:
    --self-name <NAME>       Required. Name the assistant answers to (e.g. Clara, Rose, Nora).
    --wake-word <PHRASE>     Voice wake phrase (default: "hey <name lowercased>").
    --redline <phrase|off>   Redline safe-phrase text, or "off" to disable (default: "Let me rephrase that.").
    --dry-run                Default. Print what would change, write nothing, exit 0.
    --execute                Actually write brain.toml and restart wm-brain.
    --no-restart             Skip wm-brain restart (config-only, implies --execute).
    --allow-principal-name   Allow --self-name=jocelyn (the principal's name — discouraged).
    --config <path>          Override brain.toml path (useful for testing against a fixture).
    -h, --help               Print this help and exit.

EXAMPLES:
    # Dry-run preview with the name Clara:
    deploy.sh --self-name Clara

    # Execute deployment with custom wake word:
    deploy.sh --self-name Clara --wake-word "okay nora" --execute

    # Config-only (no restart), against a fixture:
    deploy.sh --self-name Clara --execute --config /tmp/fixture.toml --no-restart

    # Rollback:
    rollback.sh

NOTES:
    Using --self-name jocelyn (the principal's name) is discouraged because it
    conflates the assistant's identity with the user's identity. Pass
    --allow-principal-name to override this guard.

    The state directory for backups is: ~/.local/share/persona-deploy-jocelyn/
EOF
}

# ── Argument parsing ─────────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
    case "$1" in
        --self-name)
            [[ $# -ge 2 ]] || die "--self-name requires a value"
            SELF_NAME="$2"; shift 2 ;;
        --wake-word)
            [[ $# -ge 2 ]] || die "--wake-word requires a value"
            WAKE_WORD="$2"; shift 2 ;;
        --redline)
            [[ $# -ge 2 ]] || die "--redline requires a value"
            REDLINE="$2"; shift 2 ;;
        --dry-run)   DRY_RUN=1; shift ;;
        --execute)   DRY_RUN=0; shift ;;
        --no-restart) NO_RESTART=1; shift ;;
        --allow-principal-name) ALLOW_PRINCIPAL_NAME=1; shift ;;
        --config)
            [[ $# -ge 2 ]] || die "--config requires a value"
            CONFIG_OVERRIDE="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown argument: $1 (try --help)" ;;
    esac
done

# ── Validation ───────────────────────────────────────────────────────────────────
[[ -n "$SELF_NAME" ]] || die "--self-name is required."

SELF_NAME_LOWER="${SELF_NAME,,}"

if [[ "$SELF_NAME_LOWER" == "jocelyn" && "$ALLOW_PRINCIPAL_NAME" -eq 0 ]]; then
    cat >&2 <<EOF
ERROR: --self-name jocelyn would name the assistant after the principal (Jocelyn, the
       elderly user). This conflates the assistant's identity with the user's identity,
       which is confusing for the user and defeats the purpose of a distinct companion.

       Choose a different name (e.g. Clara, Rose, Nora, Wren) and re-run.

       If you intentionally want to use the principal's name, pass --allow-principal-name
       to override this guard. You will not receive this warning again for that run.
EOF
    exit 1
fi

if [[ "$ALLOW_PRINCIPAL_NAME" -eq 1 && "$SELF_NAME_LOWER" == "jocelyn" ]]; then
    echo "WARNING: --allow-principal-name passed. Proceeding with self_name=jocelyn." >&2
    echo "         This is strongly discouraged. Consider a distinct companion name." >&2
fi

# ── Resolve paths ────────────────────────────────────────────────────────────────
if [[ -n "$CONFIG_OVERRIDE" ]]; then
    CONFIG_PATH="$CONFIG_OVERRIDE"
else
    CONFIG_PATH="$DEFAULT_CONFIG"
fi

[[ -f "$CONFIG_PATH" ]] || die "brain.toml not found at: $CONFIG_PATH"

# ── Resolve wmd binary ───────────────────────────────────────────────────────────
WMD=""
for candidate in \
    "$(command -v wmd 2>/dev/null || true)" \
    "$HOME/wintermute/wintermute-brain/target/release/wmd"; do
    if [[ -x "$candidate" ]]; then
        WMD="$candidate"
        break
    fi
done
[[ -n "$WMD" ]] || die "wmd not found on PATH or at ~/wintermute/wintermute-brain/target/release/wmd"

# ── Resolve wake word ────────────────────────────────────────────────────────────
if [[ -z "$WAKE_WORD" ]]; then
    WAKE_WORD="hey ${SELF_NAME_LOWER}"
fi

# ── DRY RUN ──────────────────────────────────────────────────────────────────────
if [[ "$DRY_RUN" -eq 1 ]]; then
    info "=== DRY RUN (pass --execute to apply) ==="
    info ""
    info "Would apply the jocelyn profile to: $CONFIG_PATH"
    info ""
    info "Profile diff (profile vs live config):"
    "$WMD" --config "$CONFIG_PATH" persona profile diff jocelyn 2>&1 || true
    info ""
    info "Additional planned overrides after profile apply:"
    info "  self_name  = \"$SELF_NAME\""
    info "  wake_word  = \"$WAKE_WORD\""
    if [[ "${REDLINE,,}" == "off" ]]; then
        info "  redline    = off"
    else
        info "  redline    = SafePhrase { safe_phrase = \"$REDLINE\" }"
    fi
    info ""
    info "No changes written."
    exit 0
fi

# ── EXECUTE ───────────────────────────────────────────────────────────────────────
info "=== EXECUTING DEPLOYMENT ==="

# 1. Snapshot backup
mkdir -p "$STATE_DIR"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP_PATH="$STATE_DIR/brain.toml.${TS}.bak"
cp "$CONFIG_PATH" "$BACKUP_PATH"
info "Snapshot saved: $BACKUP_PATH"

# 2. Apply the jocelyn profile (writes [persona] section with forbidden_terms, introduction, etc.)
info "Applying jocelyn profile..."
"$WMD" --config "$CONFIG_PATH" persona profile apply jocelyn --write 2>&1
info "Profile applied."

# 3. Patch self_name, wake_word, and [persona].redline via Python toml-safe edit.
#    We do this in Python to avoid corrupting other sections.
info "Patching self_name=\"$SELF_NAME\", wake_word=\"$WAKE_WORD\", redline..."

REDLINE_VAL="$REDLINE"
SELF_NAME_VAL="$SELF_NAME"
WAKE_WORD_VAL="$WAKE_WORD"

python3 - "$CONFIG_PATH" "$SELF_NAME_VAL" "$WAKE_WORD_VAL" "$REDLINE_VAL" <<'PYEOF'
import sys, re

config_path = sys.argv[1]
self_name   = sys.argv[2]
wake_word   = sys.argv[3]
redline_raw = sys.argv[4]

with open(config_path, 'r') as f:
    text = f.read()

# Helper: replace or insert a key in the [persona] section (not [persona.xxx] subsections).
def set_persona_key(text, key, value_str):
    """Set key = value_str in the [persona] section.
    value_str is a raw TOML value (e.g. '"Clara"' or 'true').
    If the key exists in [persona], replace it. Otherwise insert after [persona] header.
    """
    # Regex: match `key = anything` within the [persona] section only.
    # The [persona] section ends when another top-level [section] starts.
    pattern = re.compile(
        r'(?m)^(\[persona\][^\[]*?)'   # capture [persona] block start
        r'(' + re.escape(key) + r'\s*=\s*[^\n]*)',
        re.DOTALL
    )
    # Simpler approach: find [persona] line, then replace the first `key = ...` before next [
    lines = text.splitlines(keepends=True)
    in_persona = False
    replaced = False
    result = []
    for line in lines:
        stripped = line.strip()
        if stripped == '[persona]':
            in_persona = True
        elif stripped.startswith('[') and stripped != '[persona]':
            # If we're leaving persona section and haven't replaced, insert before
            if in_persona and not replaced:
                result.append(f'{key} = {value_str}\n')
                replaced = True
            in_persona = False
        if in_persona and not replaced:
            m = re.match(r'^(\s*)' + re.escape(key) + r'\s*=\s*.*$', line)
            if m:
                result.append(f'{m.group(1)}{key} = {value_str}\n')
                replaced = True
                continue
        result.append(line)
    if not replaced:
        # Append at end (shouldn't happen if profile was applied first)
        result.append(f'{key} = {value_str}\n')
    return ''.join(result)

def remove_persona_subsection(text, subsection):
    """Remove [persona.subsection] and its keys (replaced by inline key)."""
    lines = text.splitlines(keepends=True)
    result = []
    in_sub = False
    for line in lines:
        stripped = line.strip()
        if stripped == f'[persona.{subsection}]':
            in_sub = True
            continue
        elif stripped.startswith('['):
            in_sub = False
        if not in_sub:
            result.append(line)
    return ''.join(result)

# Set self_name
text = set_persona_key(text, 'self_name', f'"{self_name}"')

# Set wake_word
text = set_persona_key(text, 'wake_word', f'"{wake_word}"')

# Set redline: remove any existing [persona.redline] subsection first,
# then set the inline key or table.
text = remove_persona_subsection(text, 'redline')
# Also remove existing inline redline key
text = set_persona_key(text, 'redline', '__PLACEHOLDER__')

if redline_raw.lower() == 'off':
    redline_toml = '{ action = "off" }'
else:
    # Escape double quotes in the safe phrase
    safe_phrase_escaped = redline_raw.replace('\\', '\\\\').replace('"', '\\"')
    redline_toml = f'{{ action = "safe_phrase", safe_phrase = "{safe_phrase_escaped}" }}'

text = text.replace('redline = __PLACEHOLDER__', f'redline = {redline_toml}')

with open(config_path, 'w') as f:
    f.write(text)

print(f"Patched: self_name={self_name!r}, wake_word={wake_word!r}, redline={redline_toml}")
PYEOF

info "Patch complete."

# 4. Restart wm-brain (unless --no-restart)
if [[ "$NO_RESTART" -eq 1 ]]; then
    info "--no-restart set; skipping wm-brain restart."
    info "To restart manually: systemctl --user restart wm-brain"
else
    if systemctl --user is-enabled wm-brain &>/dev/null 2>&1; then
        info "Restarting wm-brain..."
        systemctl --user restart wm-brain
        info "wm-brain restarted."
    else
        info "wm-brain unit not found or not enabled. To apply config, run:"
        info "  systemctl --user restart wm-brain"
    fi
fi

# 5. Verify: show diff (should be only self_name/wake_word/redline deltas)
info ""
info "=== VERIFICATION ==="
info "Remaining diff vs jocelyn profile (should be only name/wake_word/redline):"
"$WMD" --config "$CONFIG_PATH" persona profile diff jocelyn 2>&1 || true
info ""
info "Deployment complete. Backup at: $BACKUP_PATH"
info "To rollback: rollback.sh [--config $CONFIG_PATH]"
