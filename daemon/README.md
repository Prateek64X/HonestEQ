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
speakers, even if the system default remains HonestEQ. Speakers use their own
per-device EQ setting (flat on this Mac). Reconnecting the previous headphones
restores their route and profile during the same daemon session. Choosing a
different physical output cancels that automatic return.

After the audio units start successfully, the daemon publishes the destination to
`/Library/Application Support/HonestEQ/routing.plist`. The existing driver reads
it once per second and updates its display name without reloading the driver.
During a transition or if no destination is available, it shows plain `HonestEQ`
rather than claiming to route to a disconnected device.

This changes HonestEQ's internal destination, not macOS's default output choice.
Keep HonestEQ selected as system output to hear the processed stream. The app's
placeholder Devices sidebar is not changed by this daemon fix.

Read-only speaker discovery, without microphone consent or audio setup:

```bash
./build/honesteq-daemon --speaker-fallback
```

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
