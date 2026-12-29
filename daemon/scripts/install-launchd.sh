#!/usr/bin/env bash
# Install the signed audio helper once. Its normal launchd process owns
# microphone onboarding; no temporary capture process or permission timeout.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE_APP="$SCRIPT_DIR/../build/HonestEQAudio.app"
SOURCE_PLIST="$SCRIPT_DIR/com.honesteq.daemon.plist"
SUPPORT_DIR="$HOME/Library/Application Support/HonestEQ"
AUDIO_DIR="$SUPPORT_DIR/Audio"
APP_DEST="$AUDIO_DIR/HonestEQAudio.app"
PLIST_DEST="$HOME/Library/LaunchAgents/com.honesteq.daemon.plist"
SERVICE="gui/$(id -u)/com.honesteq.daemon"

if [ ! -x "$SOURCE_APP/Contents/MacOS/honesteq-daemon" ]; then
    echo "Build the audio helper first: cd \"$SCRIPT_DIR/..\" && make"
    exit 1
fi
if [ ! -d "/Library/Audio/Plug-Ins/HAL/HonestEQ.driver" ]; then
    echo "Install the HonestEQ HAL driver first."
    exit 1
fi

codesign --verify --strict --all-architectures "$SOURCE_APP"
mkdir -p "$AUDIO_DIR" "$HOME/Library/LaunchAgents" "$SUPPORT_DIR/InstallBackups"
STAGE_DIR="$(mktemp -d "$AUDIO_DIR/.install.XXXXXX")"
BACKUP_DIR="$(mktemp -d "$SUPPORT_DIR/InstallBackups/permissions.XXXXXX")"
ditto "$SOURCE_APP" "$STAGE_DIR/HonestEQAudio.app"
codesign --verify --strict --all-architectures "$STAGE_DIR/HonestEQAudio.app"
cp "$SOURCE_PLIST" "$STAGE_DIR/agent.plist"
/usr/libexec/PlistBuddy -c "Set :ProgramArguments:0 $APP_DEST/Contents/MacOS/honesteq-daemon" "$STAGE_DIR/agent.plist"
/usr/libexec/PlistBuddy -c "Set :EnvironmentVariables:HOME $HOME" "$STAGE_DIR/agent.plist"
plutil -lint "$STAGE_DIR/agent.plist"
if [ -f "$PLIST_DEST" ]; then
    cp "$PLIST_DEST" "$BACKUP_DIR/agent.plist"
fi

WAS_LOADED=0
if launchctl print "$SERVICE" >/dev/null 2>&1; then WAS_LOADED=1; fi
INSTALL_STARTED=0
PREVIOUS_APP_MOVED=0
NEW_APP_INSTALLED=0
rollback() {
    if [ "$INSTALL_STARTED" -eq 1 ]; then
        launchctl bootout "$SERVICE" 2>/dev/null || true
        if [ "$NEW_APP_INSTALLED" -eq 1 ] && [ -d "$APP_DEST" ]; then
            mv "$APP_DEST" "$BACKUP_DIR/failed-HonestEQAudio.app"
        fi
        if [ "$PREVIOUS_APP_MOVED" -eq 1 ]; then
            mv "$BACKUP_DIR/HonestEQAudio.app" "$APP_DEST"
        fi
        if [ -f "$BACKUP_DIR/agent.plist" ]; then
            cp "$BACKUP_DIR/agent.plist" "$PLIST_DEST"
            if [ "$WAS_LOADED" -eq 1 ]; then
                launchctl bootstrap "gui/$(id -u)" "$PLIST_DEST" || true
            fi
        elif [ -f "$PLIST_DEST" ]; then
            mv "$PLIST_DEST" "$BACKUP_DIR/failed-agent.plist"
        fi
    fi
    echo "Installation failed. Backup: $BACKUP_DIR" >&2
}
trap rollback ERR

# Preserve existing routing/profile/volume files.
if [ ! -f "$SUPPORT_DIR/daemon-state.plist" ]; then
    plutil -create xml1 "$STAGE_DIR/state.plist"
    /usr/libexec/PlistBuddy -c "Add :outputDeviceName string External Headphones" "$STAGE_DIR/state.plist"
    mv "$STAGE_DIR/state.plist" "$SUPPORT_DIR/daemon-state.plist"
fi

echo "Installing HonestEQ Audio. Audio pauses briefly."
if [ "$WAS_LOADED" -eq 1 ]; then launchctl bootout "$SERVICE"; fi
INSTALL_STARTED=1
if [ -d "$APP_DEST" ]; then
    mv "$APP_DEST" "$BACKUP_DIR/HonestEQAudio.app"
    PREVIOUS_APP_MOVED=1
fi
mv "$STAGE_DIR/HonestEQAudio.app" "$APP_DEST"
NEW_APP_INSTALLED=1
mv "$STAGE_DIR/agent.plist" "$PLIST_DEST"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# macOS looks the helper up by its identifier, for example to show its icon in
# the microphone menu. Every copy with that identifier counts, so make the
# installed one the only copy it knows: the build copy and the backup of the
# previous install would otherwise answer, with an old icon or none.
"$LSREGISTER" -u "$SOURCE_APP" >/dev/null 2>&1 || true
if [ "$PREVIOUS_APP_MOVED" -eq 1 ]; then
    "$LSREGISTER" -u "$BACKUP_DIR/HonestEQAudio.app" >/dev/null 2>&1 || true
fi
"$LSREGISTER" -f "$APP_DEST"
launchctl bootstrap "gui/$(id -u)" "$PLIST_DEST"
trap - ERR
rmdir "$STAGE_DIR"

echo "Installed: $APP_DEST"
echo "Backup: $BACKUP_DIR"
echo "The normal HonestEQ Audio process requests microphone consent if needed."
echo "Click Allow in the macOS dialog. There is no consent timeout."
echo "A denied permission stops the helper without automatic retries."
echo "After changing permission in System Settings, restart with:"
echo "  launchctl kickstart -k $SERVICE"
echo "Logs: /tmp/honesteq-daemon.log"
