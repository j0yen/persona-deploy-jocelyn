#!/usr/bin/env bash
# rollback.sh — Restores the most recent timestamped brain.toml backup made by deploy.sh.
#
# Usage: rollback.sh [--config <path>] [--no-restart]

set -euo pipefail

STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/persona-deploy-jocelyn"
DEFAULT_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/wintermute/brain.toml"
CONFIG_PATH="$DEFAULT_CONFIG"
NO_RESTART=0

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo "[rollback] $*"; }

usage() {
    cat <<'EOF'
rollback.sh — Restore the most recent deploy.sh backup of brain.toml.

USAGE:
    rollback.sh [options]

OPTIONS:
    --config <path>   Override brain.toml path (must match the path used during deploy).
    --no-restart      Skip wm-brain restart after restore.
    -h, --help        Print this help and exit.

NOTES:
    Backups are stored in: ~/.local/share/persona-deploy-jocelyn/
    The most recent timestamped backup (brain.toml.YYYYMMDDTHHMMSSz.bak) is restored.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --config)
            [[ $# -ge 2 ]] || die "--config requires a value"
            CONFIG_PATH="$2"; shift 2 ;;
        --no-restart) NO_RESTART=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown argument: $1 (try --help)" ;;
    esac
done

# Find the most recent backup
LATEST_BACKUP=""
if [[ -d "$STATE_DIR" ]]; then
    LATEST_BACKUP="$(ls -1t "$STATE_DIR"/brain.toml.*.bak 2>/dev/null | head -n1 || true)"
fi

[[ -n "$LATEST_BACKUP" ]] || die "No backups found in $STATE_DIR. Nothing to restore."

info "Restoring from backup: $LATEST_BACKUP"
info "Destination: $CONFIG_PATH"

# Verify the destination exists (so we're overwriting a real file, not writing to the wrong place)
[[ -f "$CONFIG_PATH" ]] || die "Destination $CONFIG_PATH does not exist. Aborting to avoid data loss."

# Byte-for-byte restore
cp "$LATEST_BACKUP" "$CONFIG_PATH"
info "Restored."

# Verify
BACKUP_SIZE="$(wc -c < "$LATEST_BACKUP")"
DEST_SIZE="$(wc -c < "$CONFIG_PATH")"
if [[ "$BACKUP_SIZE" -ne "$DEST_SIZE" ]]; then
    die "Size mismatch after restore ($BACKUP_SIZE vs $DEST_SIZE). Manual inspection required."
fi
info "Verification passed (${DEST_SIZE} bytes)."

# Restart wm-brain
if [[ "$NO_RESTART" -eq 1 ]]; then
    info "--no-restart set; skipping wm-brain restart."
    info "To restart manually: systemctl --user restart wm-brain"
else
    if systemctl --user is-enabled wm-brain &>/dev/null 2>&1; then
        info "Restarting wm-brain..."
        systemctl --user restart wm-brain
        info "wm-brain restarted."
    else
        info "wm-brain unit not found. To apply config, run:"
        info "  systemctl --user restart wm-brain"
    fi
fi

info "Rollback complete. Restored: $LATEST_BACKUP"
