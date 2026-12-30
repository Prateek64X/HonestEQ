# HonestEQ — Companion Daemon

Runs alongside the driver. Opens HonestEQ as an input device (reading its loopback),
processes audio through the DSP chain, and writes to the user's real output device
(e.g. External Headphones).

## Build

```bash
cd daemon
make
make test
```

Produces the signed `build/HonestEQAudio.app` helper and a development
executable at `build/honesteq-daemon`. Both architectures are signed and verified.
Tests mock the permission API; they do not request microphone access.

## Install and run

```bash
./scripts/install-launchd.sh
```

Installs the helper at `~/Library/Application Support/HonestEQ/Audio/HonestEQAudio.app`
and starts the normal LaunchAgent. It preserves existing profiles and routing.
Select the physical output in macOS Sound Settings so the daemon adopts it, then
select HonestEQ as the system output. The app's Devices sidebar is still a placeholder.

On first use, click **Allow** for **HonestEQ Audio**. The helper waits for the decision
before creating audio units. The microphone permission covers the virtual input
used to read music, not intentional capture from the headset's physical microphone.
There is no temporary permission process or fixed consent timeout.

Denial or restriction stops the helper without automatic retries. After enabling
HonestEQ Audio in System Settings → Privacy & Security → Microphone, restart it:

```bash
launchctl kickstart -k "gui/$(id -u)/com.honesteq.daemon"
tail -50 /tmp/honesteq-daemon.log
```

Do not run a second copy from a terminal while the LaunchAgent is loaded. Direct
terminal launches can have different privacy attribution from the installed helper.
Rebuilding does not replace the installed executable; rerun the installer to update it.

## Headphone unplug and live device name

When the selected headphones disappear, the daemon routes to the Mac's built-in
speakers. If HonestEQ was the system output at that moment, the daemon also
moves the macOS output selection to the speakers, because macOS never leaves a
virtual device by itself. Speakers use their own per-device EQ setting (flat on
this Mac). Reconnecting the previous headphones restores their route and
profile during the same daemon session. Choosing a different physical output
cancels that automatic return.

When macOS selects a physical device by itself after a plug or unplug, and that
device has its EQ on, the daemon selects HonestEQ again. A device that you
select by hand stays selected. The daemon tells the two apart by timing: a
system switch comes within 3 seconds of a device appearing or disappearing
(`HONESTEQ_SYSTEM_SWITCH_WINDOW_NS` in `OutputFallback.h`).

The app's `Settings > Auto-Switch Output to HonestEQ` menu item turns both automatic
selection changes off. With the item off, the daemon changes only its internal
destination. The daemon reads the key `autoSwitchOutput` in the defaults domain
`com.honesteq.audio` on each plug or unplug. A missing key means on.

```bash
./build/honesteq-daemon --auto-switch-status
```

When the output changes, the daemon sends the destination name to the driver before
it selects HonestEQ. The driver updates its display name at once, without a reload. The daemon
also writes the name to `/Library/Application Support/HonestEQ/routing.plist`; the
driver reads that file once, when it loads. Install the driver together
with the daemon: this driver does not take the name from an older daemon.
If audio cannot start or no destination is available, it shows plain `HonestEQ`
rather than claiming to route to a disconnected device.

A plug or unplug is the only case where the daemon changes macOS's default
output choice. At startup it changes only HonestEQ's internal destination. The app's placeholder Devices sidebar is not
changed by this daemon fix.

Read-only speaker discovery, without microphone consent or audio setup:

```bash
./build/honesteq-daemon --speaker-fallback
```

## Filter types

The daemon applies each band of a profile as a peaking filter (`PK`). A profile
file can name a different type (`LS`, `HS`, `LP`, and more). The app keeps that
type in the file, but the daemon uses only the frequency, the gain, and Q. The
editor shows and draws each band as a peak, and thus the sound agrees with the
screen. `make test` contains a check of this behavior.

## Signing across updates

The default `CODESIGN_IDENTITY=-` uses ad-hoc signing. It supports consent reuse
for the installed build, but does not guarantee reuse after a changed build.
For certificate-based signing, use the same valid identity for supported updates:

```bash
make clean
make CODESIGN_IDENTITY="Your signing certificate identity"
./scripts/install-launchd.sh
```

See [the permission investigation](../docs/future-refactor-permissions-asked.md)
for the original evidence, this fix, and remaining routing work.
