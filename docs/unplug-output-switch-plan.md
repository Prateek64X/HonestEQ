# HonestEQ: system output selection on headphone plug and unplug

Date: 2026-12-29.

Scope: the daemon only. The HAL driver, the DSP code, and the app do not change.

## Problem

1. The user connects the headphones. macOS selects `External Headphones`.
2. The user selects `HonestEQ` as the system output.
3. The user disconnects the headphones. `External Headphones` goes out of the device list.
4. The Sound menu continues to show `HonestEQ` as the selected output.

The user expects macOS to select `MacBook Air Speakers` at step 4.

## Cause

macOS selects a different output only when the selected device goes away.
HonestEQ is a virtual device, and it never goes away.
Thus macOS does not change the selection.

The daemon already sees the unplug. The log at `/tmp/honesteq-daemon.log` shows this line:

```text
[device] 'External Headphones' disconnected — falling back to 'MacBook Air Speakers'.
```

But the daemon changed only its internal destination.
The sound came from the speakers through HonestEQ, and the selection stayed on HonestEQ.

## Is the change possible

Yes. A user process can set the default output device of macOS.
The call is `AudioObjectSetPropertyData` with the selector `kAudioHardwarePropertyDefaultOutputDevice`.
The call needs no entitlement, no consent prompt, and no administrator rights.

## Change

| File / function | Change |
|---|---|
| `daemon/main.c`: `set_default_output_device()` | New function. It sets the default output device of macOS and writes a log line if the call fails. |
| `daemon/main.c`: `reconcile_output_devices()` | After the fallback to the speakers, the function reads the default output. If the default output is HonestEQ, the function sets the speakers as the default output. |
| `daemon/README.md` | The section "Headphone unplug and live device name" describes the new behavior. |

The parts that the change uses were already in the daemon:

- `device_list_changed()` runs each time the device list changes.
- `device_still_present()` tells if the routing target is in the device list.
- `honesteq_find_builtin_speakers()` finds the built-in speakers.

## Sequence after the change

1. The user disconnects the headphones.
2. macOS removes `External Headphones` from the device list.
3. `device_list_changed()` calls `reconcile_output_devices()`.
4. The routing target is not in the device list. The daemon routes to the speakers.
5. If the default output is HonestEQ, the daemon sets the speakers as the default output.
6. macOS sends a default-output notification. `reconcile_default_output()` does nothing, because the speakers are already the routing target.
7. The user connects the headphones again. macOS selects `External Headphones`. The daemon restores the headphone route and profile.
8. If the headphones have their EQ on, the daemon selects `HonestEQ` (part 2).

If the default output is not HonestEQ at step 5, the daemon does not change the selection.

## Part 2: select HonestEQ again after a system switch

### Problem

When the user connects the headphones, macOS selects `External Headphones` at full volume.
The user controls the volume through HonestEQ, and must select `HonestEQ` by hand each time.

### Rule

After macOS changes the output by itself, the daemon reads the EQ state of the new device.
The EQ state is the `enabled` flag and the profile name in `DeviceProfiles.plist`.

| Who changed the output | EQ state of the new device | Result |
|---|---|---|
| macOS (plug or unplug) | On | The daemon selects `HonestEQ`. The new device becomes the routing target. |
| macOS (plug or unplug) | Off | The new device stays selected. |
| The user (Sound menu, Control Center, System Settings) | On or off | The daemon does not change the selection. |

The same rule applies to the unplug fallback of part 1.
If the speakers have their EQ on, `HonestEQ` stays selected and routes to the speakers.

### How the daemon tells a system switch from a manual selection

Core Audio does not tell who changed the default output. The daemon uses timing.

- A plug or unplug causes two notifications: the device list changes, and the default output changes.
- A manual selection causes only one notification: the default output changes.

Thus the daemon records the time of each notification.
If the two times are 3 seconds or less apart, the change is a system switch.
The order of the two notifications does not matter.
A device-list notification counts only when the number of devices changes.

The limit is `HONESTEQ_SYSTEM_SWITCH_WINDOW_NS` in `daemon/OutputFallback.h`.
If macOS selects a slow device (for example Bluetooth) later than 3 seconds, increase the limit.

### Change

| File / function | Change |
|---|---|
| `daemon/OutputFallback.c`: `honesteq_is_system_switch()` | New function. It compares the two times with the limit. |
| `daemon/main.c`: `reselect_honesteq_after_system_switch()` | New function. If the change is a system switch and the selected device has its EQ on, it selects `HonestEQ`. |
| `daemon/main.c`: `device_eq_enabled()` | New function. It reads the EQ state of a device from `DeviceProfiles.plist`. |
| `daemon/main.c`: `device_list_changed()` | Records the time when the number of devices changes. Then it calls the new function. |
| `daemon/main.c`: `reconcile_default_output()` | Records the time when a physical device becomes the default output. Then it calls the new function. |
| `daemon/main.c`: `reconcile_output_devices()` | The unplug fallback moves the selection to the speakers only if the speakers have their EQ off. |
| `daemon/tests/test_output_fallback.c` | Tests for the timing rule: the two orders, the limit, a late manual selection, and missing notifications. |

### Limits of the timing rule

- If the user selects a device by hand less than 3 seconds from a plug or unplug, the daemon reads that selection as a system switch.
- The bare device plays for a short time before `HonestEQ` takes over. If audio plays during the plug, a short part can play at the device volume.
- On a Mac where the headphone jack is not a separate device, no notification occurs and the rule does nothing.

## Part 3: one setting for the two automatic changes

The app has a `Settings` menu in the menu bar with one item: `Auto-Switch Output to HonestEQ`.
The item is on by default.

Part 1 and part 2 are one rule with two directions.
After a plug or unplug, the daemon selects `HonestEQ` if the new device has its EQ on.
If the new device has its EQ off, the daemon selects the device.
Thus one setting controls the two directions.

| `Auto-Switch Output to HonestEQ` | Result |
|---|---|
| On | Part 1 and part 2 apply. |
| Off | The daemon does not change the macOS output selection. It continues to change its internal routing target. |

### How the setting gets to the daemon

- The app stores the key `autoSwitchOutput` in the defaults domain `com.honesteq.audio`.
- The daemon reads the key on each plug or unplug. A change needs no signal and no restart.
- If the key is not there, the setting is on.

| File / function | Change |
|---|---|
| `app/Sources/HonestEQ/HonestEQApp.swift` | Adds the `Settings` menu and the `Auto-Switch Output to HonestEQ` item. |
| `daemon/main.c`: `auto_switch_output_enabled()` | New function. It reads the key. The two automatic changes call it. |
| `daemon/main.c`: `main()` | Adds the read-only `--auto-switch-status` option. |

To read or change the setting from a shell:

```bash
./daemon/build/honesteq-daemon --auto-switch-status
```

```bash
defaults write com.honesteq.audio autoSwitchOutput -bool false
```

## Not in this change

- The daemon does not change the selection at startup. At login, the device list can be incomplete for some seconds, and a change at that time can be wrong.
- If the headphone device goes away while the headphones stay connected and macOS does not select it again, the selection stays on the speakers.

## Install

The change is in the daemon. A reinstall of the HAL driver is not necessary.

```bash
cd daemon && make && make test && ./scripts/install-launchd.sh
```

## Verification

| Check | Result |
|---|---|
| Universal build (`make`) | Passed for arm64 and x86_64 on 2026-12-29. Both slices contain the new log string. |
| Unit tests (`make test`) | Passed: the permission tests and the speaker fallback tests. No test covers the new call, because the call needs real hardware. |
| Installed daemon starts | Passed. macOS showed one microphone consent dialog for the changed build, and the user allowed it. PID `4382` started at 48 kHz on `MacBook Air Speakers` and registered the two listeners. |
| Part 1: physical unplug with `HonestEQ` selected | Passed two times on 2026-12-29. The log shows `[default] moving system output from HonestEQ to 'MacBook Air Speakers'.` after each unplug. |
| Part 2: build, tests, and install | Passed. The timing tests are in `make test`. PID `5193` started on `External Headphones` after one microphone consent dialog. |
| Part 2: physical plug, and manual selection | Pending. Only the user can do this check. |
| Part 3: build and install | Passed. The app and the daemon build. PID `6231` started after one microphone consent dialog. |
| Part 3: the daemon reads the setting | Passed. `--auto-switch-status` on the installed daemon shows `on` with no key, and `off` after `defaults write ... -bool false`. |
| Part 3: the menu item, and a plug with the item off | Pending. Only the user can do this check. |

For the physical check, do these steps:

1. Connect the headphones. Make sure that the Sound menu shows `HonestEQ` and that the log shows the first line below.
2. Disconnect the headphones. Make sure that the Sound menu shows `MacBook Air Speakers` and that the log shows the second line below.
3. Connect the headphones. Select `External Headphones` by hand. Make sure that the selection stays on `External Headphones`.

```text
[default] system selected 'External Headphones' (EQ on) — selecting HonestEQ again.
[default] moving system output from HonestEQ to 'MacBook Air Speakers'.
```
