#!/usr/bin/env bash
# Remove the HonestEQ HAL driver and its system-wide state.
#
# Cleans up:
#   1. /Library/Audio/Plug-Ins/HAL/HonestEQ.driver         (the driver bundle)
#   2. /Library/Application Support/HonestEQ/              (system state — driver-state.plist)
#
# Then restarts coreaudiod so the virtual "HonestEQ" device disappears
# immediately from System Settings → Sound.
#
# This does NOT remove the daemon (launchd agent) or your user profile
# files. For a full removal, also run:
#   daemon/scripts/uninstall-launchd.sh
#
# Options:
#   --keep-state   Remove the driver but leave /Library/Application Support/HonestEQ/
#                  intact (preserves your saved volume/mute setting).

set -euo pipefail

KEEP_STATE=0
for arg in "$@"; do
    case "$arg" in
        --keep-state) KEEP_STATE=1 ;;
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

DRIVER_DEST="/Library/Audio/Plug-Ins/HAL/HonestEQ.driver"
STATE_DIR="/Library/Application Support/HonestEQ"

echo "=============================================================="
echo "  Removing HonestEQ HAL driver"
echo "=============================================================="

# 1. Driver bundle -----------------------------------------------------------
if [ -d "$DRIVER_DEST" ]; then
    echo "  Removing driver bundle: $DRIVER_DEST"
    sudo rm -rf "$DRIVER_DEST"
else
    echo "  (Driver bundle not installed — nothing to remove at $DRIVER_DEST)"
fi

# 2. System state ------------------------------------------------------------
if [ "$KEEP_STATE" -eq 0 ]; then
    if [ -d "$STATE_DIR" ]; then
        echo "  Removing system state:   $STATE_DIR"
        sudo rm -rf "$STATE_DIR"
    fi
else
    echo "  Preserving system state ($STATE_DIR) — --keep-state was set."
fi

# 3. Restart coreaudiod so macOS forgets the HonestEQ virtual device --------
echo "  Restarting coreaudiod ..."
sudo killall -9 coreaudiod 2>/dev/null || true

echo ""
echo "Done. 'HonestEQ' should no longer appear in System Settings → Sound → Output."
echo ""

# Friendly hint about the daemon side ---------------------------------------
DAEMON_PLIST="$HOME/Library/LaunchAgents/com.honesteq.daemon.plist"
DAEMON_STATE="$HOME/Library/Application Support/HonestEQ"
if [ -f "$DAEMON_PLIST" ] || [ -d "$DAEMON_STATE" ]; then
    echo "Note: the daemon (launchd agent) and its user state still exist."
    echo "For a complete uninstall, also run:"
    echo "  \"$(cd "$(dirname "$0")/../../daemon/scripts" 2>/dev/null && pwd)/uninstall-launchd.sh\""
fi
