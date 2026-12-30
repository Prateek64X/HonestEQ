# HonestEQ — Install / Uninstall / Reinstall

Practical step-by-step guide. The commands use `$REPO` for the folder where
you cloned HonestEQ. Set it one time in each new terminal window, from that folder:

```bash
REPO="$(pwd)"
```

---

## First-time install

### 1. Build and install the HAL driver (needs sudo)

```bash
cd "$REPO/driver"
make clean && make
sudo ./scripts/install.sh
```

Restarts coreaudiod. Adds `HonestEQ` to the audio device list. Also
creates the system-side state directory:

- `/Library/Application Support/HonestEQ/` — permissions `0777`, shared
  between coreaudiod and the daemon.

### 2. Build and install the daemon (auto-start via launchd)

```bash
cd "$REPO/daemon"
make clean && make
./scripts/install-launchd.sh
```

Steps the installer runs:

1. Verifies the signed helper bundle for both architectures.
2. Stages the bundle and backs up the previous helper and LaunchAgent.
3. Stops the existing LaunchAgent and installs `HonestEQAudio.app` under
   `~/Library/Application Support/HonestEQ/Audio/`. Existing state is preserved.
   A missing state file gets `External Headphones` as the initial target.
4. Starts the normal LaunchAgent. This process requests microphone consent
   once before opening the virtual input. **Click Allow** for **HonestEQ Audio**.
   There is no temporary warm-up process or consent timeout.

The permission is for the app identity, not each headphone. A valid grant should
be reused for restarts and reconnects. Denial or restriction stops the helper
without a restart loop. Enable it in System Settings → Privacy & Security →
Microphone, then run `launchctl kickstart -k "gui/$(id -u)/com.honesteq.daemon"`.

The default build is ad-hoc signed. Consent reuse across a changed build is not
guaranteed. Use a stable certificate identity with `make CODESIGN_IDENTITY="..."`
for signed updates; run `make clean` before switching identities. Rebuilding
alone does not update the installed helper. Rerun `install-launchd.sh`.

### 3. Copy profile files into the user Profiles folder

The daemon expects saved EQ profiles at:

```
~/Library/Application Support/HonestEQ/Profiles/<name>.txt
```

Copy the source profiles from the repo:

```bash
mkdir -p "$HOME/Library/Application Support/HonestEQ/Profiles"
cp "$REPO/profiles/"*.txt \
   "$HOME/Library/Application Support/HonestEQ/Profiles/"

ls "$HOME/Library/Application Support/HonestEQ/Profiles/"
```

Should list `sony_ch720n_neutral_sennheiser.txt`, `sony_ch720n_neutral.txt`,
`flat.txt`, etc.

### 4. Configure per-device auto-switching

The daemon reads `DeviceProfiles.plist` to decide which profile to apply
per output device. Map each device you care about:

```bash
cat > "$HOME/Library/Application Support/HonestEQ/DeviceProfiles.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>External Headphones</key>
    <dict>
        <key>profile</key>
        <string>sony_ch720n_neutral_sennheiser</string>
        <key>enabled</key>
        <true/>
    </dict>
    <key>MacBook Air Speakers</key>
    <dict>
        <key>profile</key>
        <string></string>
        <key>enabled</key>
        <false/>
    </dict>
</dict>
</plist>
PLIST
```

Semantics:

- `enabled: true` + valid `profile` → EQ is applied for that device
- `enabled: false` OR empty `profile` → EQ off (flat passthrough)
- Device not listed → EQ off (unmapped)

### 5. Restart daemon so it picks up the new config

```bash
launchctl kickstart -k gui/$(id -u)/com.honesteq.daemon
sleep 3
grep -E "device-profile|Output device" /tmp/honesteq-daemon.log | tail -3
```

Expected log:

```
Output device 'External Headphones' found (id=XX)
[device-profile] 'External Headphones' → 'sony_ch720n_neutral_sennheiser' (EQ on).
```

### 6. Select HonestEQ as system output

Open **System Settings → Sound → Output**. Click **HonestEQ**
(shown as `HonestEQ (External Headphones)` — the parenthetical is the
current routing target).

macOS remembers the choice per session — you only need to click once.

---

## Uninstall

### Safe uninstall — keeps your profiles for reinstall

```bash
"$REPO/daemon/scripts/uninstall-launchd.sh" --keep-profiles
sudo "$REPO/driver/scripts/uninstall.sh"
```

Removes:
- launchd agent + running daemon
- HAL driver bundle from `/Library/Audio/Plug-Ins/HAL/`
- Daemon and driver state files (`daemon-state.plist`, `routing.plist`,
  `driver-state.plist`, `DeviceProfiles.plist`)

Keeps:
- `~/Library/Application Support/HonestEQ/Profiles/*.txt` — your saved EQs
- `~/Library/Application Support/HonestEQ/active_profile.txt` — last-loaded

### Full nuke — remove everything including profiles

```bash
"$REPO/daemon/scripts/uninstall-launchd.sh"
sudo "$REPO/driver/scripts/uninstall.sh"
```

### Verify uninstall

```bash
# HonestEQ should NOT appear
system_profiler SPAudioDataType 2>/dev/null | grep -i honesteq

# No daemon running
ps aux | grep honesteq-daemon | grep -v grep

# No launchd agent loaded
launchctl list | grep honesteq

# State directories gone (except Profiles/ if you used --keep-profiles)
ls "/Library/Application Support/HonestEQ" 2>&1
ls "$HOME/Library/Application Support/HonestEQ" 2>&1
```

All four should return nothing (or "No such file or directory").

---

## Reinstall (after safe uninstall)

Since profiles are preserved, this is faster than a first-time install —
just install driver + daemon + configure per-device auto-switching:

```bash
# 1. Driver
cd "$REPO/driver"
make clean && make
sudo ./scripts/install.sh

# 2. Daemon
cd "$REPO/daemon"
make clean && make
./scripts/install-launchd.sh
```

Your Profiles/ folder is still there — no need to re-copy.

### Re-create DeviceProfiles.plist (uninstall removes it)

```bash
cat > "$HOME/Library/Application Support/HonestEQ/DeviceProfiles.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>External Headphones</key>
    <dict>
        <key>profile</key>
        <string>sony_ch720n_neutral_sennheiser</string>
        <key>enabled</key>
        <true/>
    </dict>
    <key>MacBook Air Speakers</key>
    <dict>
        <key>profile</key>
        <string></string>
        <key>enabled</key>
        <false/>
    </dict>
</dict>
</plist>
PLIST

launchctl kickstart -k gui/$(id -u)/com.honesteq.daemon
```

Then pick HonestEQ in Sound settings.

---

## Common troubleshooting

### "HonestEQ isn't showing up in Sound settings"

```bash
# 1. Is the driver installed?
ls -la /Library/Audio/Plug-Ins/HAL/HonestEQ.driver 2>&1

# 2. If yes, force coreaudiod to reload it
sudo killall -9 coreaudiod
sleep 3

# 3. Verify HonestEQ appears
system_profiler SPAudioDataType 2>/dev/null | grep -i honesteq
```

### "EQ isn't applying (log says 'device unmapped')"

DeviceProfiles.plist doesn't have an entry for the current device.
Recreate it (see step 4 above). Then:

```bash
launchctl kickstart -k gui/$(id -u)/com.honesteq.daemon
```

### "EQ isn't applying (log says 'source profile not found')"

Profile file missing from `~/Library/Application Support/HonestEQ/Profiles/`.

```bash
# Copy from repo
mkdir -p "$HOME/Library/Application Support/HonestEQ/Profiles"
cp "$REPO/profiles/"*.txt \
   "$HOME/Library/Application Support/HonestEQ/Profiles/"

# Restart daemon
launchctl kickstart -k gui/$(id -u)/com.honesteq.daemon
```

### "Volume slider is stuck or greyed out"

Driver state is off. Rebuild + reinstall driver:

```bash
cd "$REPO/driver"
make clean && make
sudo ./scripts/install.sh
```

### "HonestEQ (X) label is wrong / not updating"

The daemon sends the device name to the driver on each output or rate switch.
Install the daemon and the driver from the same version.
If the label is stale:

```bash
# 1. Check what daemon thinks the current routing target is
cat /Library/Application\ Support/HonestEQ/routing.plist

# 2. Force System Settings UI to refresh
killall "System Settings" 2>/dev/null
```

### "Mic permission dialog appears 7 times on plug/unplug"

The confirmed incident involved `honesteq-daemon`, not browser tabs. TCC rejected
the old executable's saved code requirement repeatedly, even after Allow.
Output changes could amplify the problem by recreating the virtual input.
See [the investigation and fix](future-refactor-permissions-asked.md).

Rebuild and install the packaged helper using step 2. Do not run the old loose
executable alongside it. Check the installed identity and daemon log:

```bash
codesign --verify --strict --all-architectures \
  "$HOME/Library/Application Support/HonestEQ/Audio/HonestEQAudio.app"
launchctl print "gui/$(id -u)/com.honesteq.daemon"
tail -50 /tmp/honesteq-daemon.log
```

After the initial grant to HonestEQ Audio, reconnecting headphones should show
no new microphone dialogs. If prompts recur, retain the TCC and daemon logs;
do not broadly reset other applications' permissions.

### "Daemon keeps crashing / restarting"

Look at the log for `[watchdog]` lines or errors:

```bash
tail -50 /tmp/honesteq-daemon.log
```

Common causes: coreaudiod hung → `sudo killall -9 coreaudiod`. Rare
cases: rebuild both driver and daemon to make sure they're in sync.

---

## File locations reference

| File | Purpose | Owner |
|---|---|---|
| `/Library/Audio/Plug-Ins/HAL/HonestEQ.driver/` | The HAL driver bundle | driver install |
| `/Library/Application Support/HonestEQ/driver-state.plist` | Volume + mute persisted state | driver |
| `/Library/Application Support/HonestEQ/routing.plist` | Current routing target (for dynamic device name) | daemon (writer), driver (reader) |
| `~/Library/LaunchAgents/com.honesteq.daemon.plist` | launchd registration | daemon install |
| `~/Library/Application Support/HonestEQ/Audio/HonestEQAudio.app` | Signed audio/permission owner (`com.honesteq.audio`) | daemon install |
| `~/Library/Application Support/HonestEQ/InstallBackups/` | Previous helper and LaunchAgent for recovery | daemon install |
| `~/Library/Application Support/HonestEQ/daemon-state.plist` | Daemon's persisted device selection | daemon |
| `~/Library/Application Support/HonestEQ/DeviceProfiles.plist` | Per-device (profile pointer, enabled) map | user (via app or hand-edit) |
| `~/Library/Application Support/HonestEQ/active_profile.txt` | Live buffer the daemon reads (EQ currently applied) | daemon (writer) + app (writer via DaemonBridge) |
| `~/Library/Application Support/HonestEQ/Profiles/<name>.txt` | Saved named profiles | user (via app or manual copy) |
| `/tmp/honesteq-daemon.log` | Daemon runtime log | launchd redirect |
