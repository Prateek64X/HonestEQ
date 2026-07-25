#!/usr/bin/env bash
# Remove the HonestEQ daemon LaunchAgent and its user state.
#
# Cleans up:
#   1. ~/Library/LaunchAgents/com.honesteq.daemon.plist   (launchd registration)
#   2. Running daemon process (SIGKILL)
#   3. ~/Library/Application Support/HonestEQ/            (user state — daemon-state.plist)
#      Optionally preserves active_profile.txt and Profiles/ (see below).
#
# This does NOT remove the HAL driver. For a full uninstall, also run:
#   driver/scripts/uninstall.sh
#
# Options:
#   --keep-profiles   Preserve active_profile.txt and the Profiles/ folder;
#                     remove everything else in the user state directory.
#                     Handy if you want to reinstall later without losing
#                     your carefully tuned EQ curves.
#   --keep-state      Remove the launchd agent but leave the entire user
#                     state directory intact.

set -euo pipefail

KEEP_PROFILES=0
KEEP_STATE=0
for arg in "$@"; do
    case "$arg" in
        --keep-profiles) KEEP_PROFILES=1 ;;
        --keep-state)    KEEP_STATE=1 ;;
        -h|--help)
            grep -E '^# ' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

PLIST="$HOME/Library/LaunchAgents/com.honesteq.daemon.plist"
STATE_DIR="$HOME/Library/Application Support/HonestEQ"

echo "=============================================================="
echo "  Removing HonestEQ daemon"
echo "=============================================================="

# 1. Unload launchd agent ---------------------------------------------------
if [ -f "$PLIST" ]; then
    echo "  Unloading launchd agent..."
    launchctl unload "$PLIST" 2>/dev/null || true
    rm -f "$PLIST"
    echo "  Removed $PLIST"
else
    echo "  (No launchd plist at $PLIST — nothing to unload.)"
fi

# 2. Kill any lingering daemon process --------------------------------------
if pgrep -x honesteq-daemon >/dev/null 2>&1; then
    echo "  Killing running honesteq-daemon..."
    pkill -9 -x honesteq-daemon || true
else
    echo "  (No running honesteq-daemon process.)"
fi

# 3. User state -------------------------------------------------------------
if [ "$KEEP_STATE" -eq 1 ]; then
    echo "  Preserving user state ($STATE_DIR) — --keep-state was set."
elif [ "$KEEP_PROFILES" -eq 1 ] && [ -d "$STATE_DIR" ]; then
    echo "  Removing user state, preserving profiles..."
    # Delete everything except the active_profile.txt file and Profiles/ dir.
    find "$STATE_DIR" -mindepth 1 -maxdepth 1 \
        ! -name 'active_profile.txt' \
        ! -name 'Profiles' \
        -exec rm -rf {} +
    echo "  Kept: $STATE_DIR/active_profile.txt, $STATE_DIR/Profiles/"
elif [ -d "$STATE_DIR" ]; then
    echo "  Removing user state: $STATE_DIR"
    rm -rf "$STATE_DIR"
fi

# 4. Optional: remove log file ---------------------------------------------
if [ -f /tmp/honesteq-daemon.log ]; then
    rm -f /tmp/honesteq-daemon.log
    echo "  Removed /tmp/honesteq-daemon.log"
fi

echo ""
echo "Done. HonestEQ daemon fully removed."
echo ""

# Friendly hint about the driver side --------------------------------------
DRIVER_DEST="/Library/Audio/Plug-Ins/HAL/HonestEQ.driver"
if [ -d "$DRIVER_DEST" ]; then
    echo "Note: the HAL driver is still installed at:"
    echo "  $DRIVER_DEST"
    echo "For a complete uninstall (removes 'HonestEQ' from Sound settings), also run:"
    echo "  \"$(cd "$(dirname "$0")/../../driver/scripts" 2>/dev/null && pwd)/uninstall.sh\""
fi
