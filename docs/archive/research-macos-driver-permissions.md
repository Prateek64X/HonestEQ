# Research — macOS microphone permission dialogs on plug/unplug

> Historical notes, superseded on 2026-10-04. These notes contain conflicting
> hypotheses and outdated repair advice. Do not use them as installation
> instructions. See the [verified investigation and fixes](../future-refactor-permissions-asked.md)
> and the [current install guide](../install.md).

## Symptom (observed by user)

| Event | # dialogs | Requester on dialog |
|---|---|---|
| Boot with MacBook Speakers as default | 4 | `honesteq-daemon` |
| Switch macOS default HonestEQ → MacBook Speakers | 4 | `honesteq-daemon` |
| Switch macOS default MacBook Speakers → HonestEQ | 0 | — |
| Switch macOS default HonestEQ → External Headphones | 4 | `honesteq-daemon` |
| Switch macOS default External Headphones → HonestEQ | 0 | — |
| Unplug wired headphones | 2 | `honesteq-daemon` |
| Plug wired headphones in | 7 | `honesteq-daemon` |

Confirmed by direct screenshot of the dialog text: **"honesteq-daemon" would
like to access the Microphone**.

Pattern:
- **Switching TO HonestEQ = 0 prompts.** Our default-output listener
  returns early on `is_honesteq_device(new_default) == true` — no rebuild,
  no AUHAL creation, no TCC check.
- **Switching AWAY from HonestEQ = 4 prompts.** The listener adopts the new
  physical device as target and schedules a rebuild. But somehow it
  triggers 4 AUHAL creations instead of 1.
- **Plug event = 7 prompts, unplug = 2 prompts.** Multiple listener types
  fire (device_list_changed, rate_change_listener, default_output_changed
  cascade), each triggering a rebuild spaced longer than the 300 ms
  debounce window.

The previous hypothesis that this was Chrome / Meet was **wrong** — the
dialog title clearly identifies the daemon.

---

## Where microphone permission is triggered on macOS

macOS `TCC` (Transparency, Consent, Control) checks `kTCCServiceMicrophone`
whenever a process attempts to **actually access** an input stream —
specifically at these CoreAudio call sites:

- `AudioUnitInitialize(unit)` on an AUHAL configured with input direction enabled
- `AudioOutputUnitStart(unit)` on an already-initialized input AUHAL
- `AudioUnitRender(inputAUHAL, ...)` when audio is pulled from the input side

If the process doesn't already have a valid TCC grant, macOS **shows the
dialog**. If it does, TCC returns "allowed" silently.

Grants are keyed by:

- Binary path (for signed executables) OR
- Code signature CDHash (for ad-hoc signed binaries)

A new grant is required each time the CDHash changes. Rebuilding the
daemon **can** invalidate the grant, but two rebuilds in a row with the
same source produce the same CDHash and reuse the same grant.

---

## Where OUR code creates input AUHALs

`daemon/main.c`:

- `setup_auhal(device_id, dir=1)` at lines ~588 — creates input direction AUHAL,
  enables input bus, binds `HonestEQ` device, sets format.
- Called by `rebuild_pipeline()` — the AUHAL is destroyed and recreated whenever
  the pipeline rebuilds.

Trigger sites for `rebuild_pipeline` (all routed through
`schedule_debounced_rebuild()` with 300 ms coalescing):

1. `rate_change_listener` — when the output device's nominal sample rate changes.
2. `device_list_changed` — when devices appear / disappear.
3. `default_output_changed` — when macOS's default output device changes.
4. `check_and_apply_device_change` (SIGHUP handler) — when app changes device.
5. Fallback in `device_list_changed` — when routing target disappears.
6. Explicit call in `main()` — startup.
7. `dispatch_after` from power `HasPoweredOn` — after sleep/wake.

Every rebuild:

- Stops + disposes both AUHALs
- Creates new input AUHAL, initializes it, starts it
- Creates new output AUHAL, initializes it, starts it

Step "initialize + start input AUHAL" is exactly where TCC checks kick in.

**In principle, if TCC has our grant, all of these should be silent.**

---

## Step-by-step flow guess for one plug event (7 dialogs)

Sequence I expect from CoreAudio on plugging in wired headphones with HonestEQ
as macOS default:

1. **Physical jack detection.** `kAudioHardwarePropertyDevices` fires — new devices
   appear:
   - `BuiltInHeadphoneOutputDevice`
   - `BuiltInHeadphoneInputDevice` (the inline mic on the TRRS cable — key detail)
2. **`device_list_changed` fires in the daemon** — we check whether `External Headphones`
   is present. On some macOS versions this device name maps to
   `BuiltInHeadphoneOutputDevice`.
3. Daemon calls `schedule_debounced_rebuild("device reconnect")`. Debounces 300 ms.
4. During the 300 ms window, **more listener events fire**:
   - `kAudioDevicePropertyDataSource` on some devices
   - `kAudioObjectPropertyName` on newly-appearing devices
   - `kAudioDevicePropertyNominalSampleRate` (rate follower)
5. Debounce collapses these into **one** pipeline rebuild.
6. Rebuild creates ONE new input AUHAL + ONE new output AUHAL. `AudioUnitInitialize` +
   `AudioOutputUnitStart` on the input AUHAL triggers **one TCC check** — but since
   the daemon has a persistent grant, no dialog.
7. Meanwhile — because `BuiltInHeadphoneInputDevice` appeared in the device list,
   **every other running process that subscribes to CoreAudio device notifications
   also gets notified**. Chrome, Firefox, Zoom, Slack, Meet, Discord, screen recorders,
   voice assistants, etc.
8. For each of those apps, if they have any tab / call / feature that recently used
   microphone (or is currently active), the app re-verifies mic access for the new
   device topology. Each verification can produce its own TCC dialog if the app
   hasn't been granted persistent mic permission for that specific device.

**So the 7 dialogs almost certainly aren't 7 HonestEQ prompts** — they're 7 different
apps (or 7 different browser tabs) re-verifying.

The 2 dialogs on unplug fit the same theory: fewer apps care about the inline mic
disappearing than about it appearing.

## Root-cause candidates (need to diagnose)

Given the dialog says `honesteq-daemon`, and TCC.db previously showed the
daemon path is granted `auth_value=2`, one of these is happening:

### A. Multiple AUHAL creations in one event

Each AudioUnitInitialize on a fresh input AUHAL triggers a TCC check.
If macOS's TCC caching is fragile, each check may prompt independently.
4 prompts per default-output switch would mean 4 rebuilds firing.

Diagnostic: watch the log during a switch and count `[rate] pipeline rebuilt`
lines.

### B. Daemon crashing / restarting

Watchdog exits or crashes cause launchd to relaunch. Each fresh daemon
process re-triggers the initial AUHAL creation. 4 restarts in quick
succession = 4 prompts.

Diagnostic: watch `ps aux | grep honesteq-daemon` PID across the switch.
If PID changes, the daemon restarted.

### C. TCC grant not sticking

The TCC.db entry might exist but for some reason macOS re-prompts on
every mic access. Reasons:
- Binary code signature (CDHash) changed since the last grant
- launchd's "responsible process" attribution differs from a direct-run
- Ad-hoc signature doesn't create a stable identity

Diagnostic: Check TCC.db right now:
```bash
sqlite3 "$HOME/Library/Application Support/com.apple.TCC/TCC.db" \
  "SELECT client, auth_value, csreq, allowed FROM access WHERE service='kTCCServiceMicrophone' AND client LIKE '%honesteq%';"
```

Also: `codesign -dvvv "$REPO/daemon/build/honesteq-daemon"`
to see the binary's current signature identity.

---

## Immediate diagnostic to run

```bash
# Terminal 1: Watch the daemon log
tail -f /tmp/honesteq-daemon.log

# Terminal 2: Watch TCC activity
log stream --predicate 'subsystem == "com.apple.TCC" AND eventMessage CONTAINS "Microphone"' \
    --info --style compact

# Terminal 3: Watch daemon PID (should stay constant)
watch -n 0.5 'pgrep -x honesteq-daemon'
```

Then switch macOS default output from HonestEQ to MacBook Speakers. Report:

1. Number of `[rate] pipeline rebuilt` lines in daemon log
2. Number of TCC access-request events in log stream
3. Whether the PID changed

That'll pinpoint which of A / B / C is happening.

---

## Can we suppress these dialogs from HonestEQ's side?

**No** — for the fundamental reason that the dialogs aren't ours. macOS's TCC
system asks each subscribing app independently. We have no API to say "please
don't ask other apps to re-verify."

Things we can do that don't fix the root cause but reduce noise:

- ✅ **Debounce rebuild** (already done — 300 ms) — collapses multiple listener
  fires into one AUHAL creation on OUR side. Doesn't affect other apps though.
- ✅ **Persistent TCC grant for the daemon** (already done at install) — HonestEQ
  itself never prompts.
- ⬜ **Suppress our own device-list change notification** — we could avoid
  triggering `PropertiesChanged` on things like the dynamic device name, which
  in theory could cascade to other listeners. Impact unknown, likely minimal.
- ⬜ **Sample-rate change listener could be removed** — reduces the number of
  events we listen for. But we need it for pitch-shift-free operation.

None of these reduce the OTHER apps' prompts.

---

## The real fix: grant persistent permission in the apps causing the prompts

To confirm which apps are prompting during your specific plug event:

```bash
# In one terminal
log stream --predicate 'subsystem == "com.apple.TCC" AND eventMessage CONTAINS "kTCCServiceMicrophone"' \
    --info --style compact
```

Then plug/unplug your headphones. Every prompt will show up as:

```
Handling access request to kTCCServiceMicrophone, from Sub:{<bundle id>}
```

The `<bundle id>` tells you which app to fix. For each app:

| App | Where to grant persistent mic access |
|---|---|
| **Google Chrome** | `chrome://settings/content/microphone` → set each mic-using site (meet.google.com etc.) to "Allow" |
| **Firefox** | `about:preferences#privacy` → Permissions → Microphone → Settings, set to "Allow" per site |
| **Zoom** | Zoom app preferences → Audio → make sure a specific mic is selected, not "Same as System" |
| **Slack** | Slack → Preferences → Audio & Video → set specific mic |
| **Discord** | User Settings → Voice & Video → set specific mic |
| **macOS System** | System Settings → Privacy & Security → Microphone → make sure the app appears in the list and is toggled on |

The dialogs stop appearing once every app the user cares about has a persistent
grant for the specific microphone device.

---

## What macOS Ventura+ does that makes this worse

Since macOS Ventura, TCC treats **each audio device as a distinct microphone**.
So Chrome may have persistent grant for "Built-in Microphone" but ask again when
"BuiltInHeadphoneInputDevice" appears (the TRRS inline mic). This is by design —
Apple wants users to consent to each new physical mic separately.

That's why:

- Plug headphones → new mic device appears → grants for it don't exist → each
  browser tab / call app re-prompts.
- Unplug headphones → device disappears → fewer prompts (only apps actively
  using it re-verify).

There's no HonestEQ-side workaround for this. It's macOS-wide behavior.

---

## Alternative long-term ideas (only if the noise becomes intolerable)

1. **Advertise HonestEQ device without a microphone endpoint at all.** The daemon
   still needs to read audio somehow — currently we do it via an input AUHAL on
   the HonestEQ device's loopback. If we could get audio to the daemon via a
   non-AUHAL mechanism (shared memory, IOKit, etc.), we wouldn't need input
   direction and TCC wouldn't classify us as mic-using at all. Significant
   architectural change. **Not viable in current AudioServerPlugIn model** —
   Apple doesn't expose that primitive publicly.

2. **Ship as a system extension (kext-alternative).** System extensions get
   different TCC treatment. Requires an Apple Developer ID and notarization.
   Overkill for personal use.

3. **Publish a userScript / TCC helper** for supported browsers/apps that
   grants persistent mic for the inline headphone mic. Fragile, per-app,
   per-macOS-version.

For personal use, the practical fix remains: **grant persistent per-site mic
permission in Chrome + close Meet tabs when swapping headphones.**

---

## Concrete next diagnostic steps for the user

1. Reproduce the prompts while `log stream --predicate 'subsystem == "com.apple.TCC" AND eventMessage CONTAINS "kTCCServiceMicrophone"' --info` is running in another terminal.
2. Note which bundle ID appears for each of the 7 prompts.
3. Grant persistent mic permission in each app's per-site settings.
4. Retest — should drop toward 0 as apps stop asking.

If any prompt shows `honesteq-daemon` as the requester (not expected), that's
a bug on our side — probably a stale TCC record. Fix by:

```bash
tccutil reset Microphone "$REPO/daemon/build/honesteq-daemon"
"$REPO/daemon/scripts/install-launchd.sh"
```

The install script re-triggers the initial prompt; clicking Allow rebuilds
the persistent grant.
