# How HonestEQ works

## The path of the sound

```text
any app
  -> HonestEQ virtual output      driver/  (loaded by coreaudiod)
  -> ring buffer in the driver
  -> HonestEQ virtual input
  -> daemon: applies the EQ       daemon/ + dsp/
  -> your headphones or speakers
```

macOS has no equivalent of the Windows APO chain that Peace uses. The supported way to change the sound of all apps is a virtual output device: a Core Audio HAL plug-in. Thus "HonestEQ" must be the selected output for the EQ to work.

| Part | Job |
|---|---|
| Driver | Shows the "HonestEQ" device. Holds the volume and the mute state. Copies the sound to the daemon. |
| Daemon | Applies the EQ and plays the sound on the real device. Follows device and sample-rate changes. Starts at login through launchd. Only one copy can run. |
| App | Edits profiles and device settings. The daemon works without it. |

## Sample rate

A wrong sample rate between two devices causes a pitch shift. HonestEQ prevents this:

- The daemon sets the HonestEQ device to the sample rate of the real device, at the start and after each change.
- It calculates the filters again for the new rate.
- The driver supports 44.1, 48, 88.2, 96, 176.4, and 192 kHz. If the real device uses a different rate, Core Audio resamples the sound.

## The EQ

- Filters: RBJ Audio EQ Cookbook biquads, in series, after the preamp.
- 64-bit math for coefficients and state. At a low frequency and a high Q, 32-bit math adds audible noise at 192 kHz.
- Direct Form I, because it stays stable when the coefficients change during playback.
- The daemon plays each band as a peaking filter, whatever type the file names. The editor also shows each band as a peak, so the sound agrees with the screen. See `eq_bridge_load_profile()` in `daemon/EqBridge.cpp`.
- There is no limiter. A positive preamp or gain can clip.

## How the app and the daemon communicate

They share files, and one signal.

1. You move a slider, or select a profile.
2. The app waits 150 ms, then writes `active_profile.txt`. Dry/Wet and the EQ switch are applied here.
3. The app sends `SIGHUP` to the daemon. The daemon loads the file without a stop in the sound.

The files in `Profiles/` change only when you click **Save**.

When the output device changes, the daemon loads the default profile of that device itself, then writes the device name to `daemon-state.plist`. The app watches the folder and follows.

## Device name

The daemon sends the name of the real device to the driver, and the driver shows `HonestEQ (<device>)`. The Sound menu reads the name only when HonestEQ gets selected. Thus the daemon sends the name first, and then selects HonestEQ.

## Microphone permission

The daemon reads the virtual input of HonestEQ, and macOS protects each audio input with the microphone permission. The daemon does not open the microphone of your headphones or your Mac.

- The permission belongs to the installed helper, `HonestEQAudio.app` (`com.honesteq.audio`). It asks one time, before it opens the input.
- If you deny it, the helper stops and does not ask again. Turn it on in **System Settings → Privacy & Security → Microphone**, then restart the daemon.
- The builds are signed ad hoc. macOS identifies an ad-hoc build by its hash, so it can ask again after each changed build. A signing certificate prevents this. See [daemon/README.md](../daemon/README.md).
- An older version showed four to seven dialogs on each plug. The cause was a loose executable whose saved permission no longer matched its hash. Do not run `build/honesteq-daemon` from a terminal while the installed helper runs.

## Files

User files, in `~/Library/Application Support/HonestEQ/`:

| File | Contents | Written by |
|---|---|---|
| `Profiles/<name>.txt` | Saved profiles | App |
| `active_profile.txt` | The EQ that you hear now | App, daemon |
| `DeviceProfiles.plist` | Default profile and switches of each device | App |
| `daemon-state.plist` | The current real device | Daemon |
| `daemon.lock` | Permits only one daemon | Daemon |
| `Audio/HonestEQAudio.app` | The installed daemon | Installer |
| `InstallBackups/` | Previous versions of the daemon | Installer |

System files:

| File | Contents |
|---|---|
| `/Library/Audio/Plug-Ins/HAL/HonestEQ.driver` | The driver |
| `/Library/Application Support/HonestEQ/driver-state.plist` | Volume and mute |
| `/Library/Application Support/HonestEQ/routing.plist` | Device name for the driver to read when it loads |
| `~/Library/LaunchAgents/com.honesteq.daemon.plist` | Starts the daemon at login |
| `/tmp/honesteq-daemon.log` | Log of the daemon |
| `/tmp/honesteq_daemon_in.wav` | The first 15 seconds of sound after each start or device change, for debugging |

## Known limits

- The daemon always writes the debug recording `/tmp/honesteq_daemon_in.wav`. It must become an option that is off by default.
- Devices are identified by name. Two devices with the same name share one entry.
- An output switch builds the input and the output again. It would be better to keep the input open.
- Bluetooth reconnects are not tested. If macOS selects a slow device more than 3 seconds after it appears, HonestEQ reads that as a selection by hand.

## Roadmap

- Signed and notarized installer
- Shelf, pass, and notch filters in the live EQ
- Menu bar icon, and open at login for the app
- Tests with Bluetooth headphones and on Intel
- Blind listening test against Peace on Windows

## Tests

```bash
(cd dsp && make test)
(cd daemon && make test)
(cd app && swift test --build-system native)
```

Tested by hand with HonestEQ 0.5.1 at 44.1, 48, 88.2, and 96 kHz, on macOS 27.3 (26C62), built with Xcode 27.3 (27C47). The earliest tested version is macOS 26.5.1. The driver and the daemon are also built for Intel, but Intel is untested.

## Offline render tool

`honesteq-render` applies a profile to a WAV file (16 / 24 / 32-bit PCM or 32-bit float, mono or stereo). Unlike the daemon, it plays shelf and pass filters as they are written. Use it to compare a profile with Peace on Windows.

```bash
cd dsp && make tool
./build/honesteq-render <profile.txt> <input.wav> <output.wav> [--start SEC] [--duration SEC]
```

## Version

The file `VERSION` holds the version number, and all the builds read it. To make a release, change the number, build, and make a git tag with the same number, for example `git tag v0.5.1`.
