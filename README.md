# HonestEQ

A system-wide parametric equalizer for macOS. Built to match the audible quality of Peace EQ (Windows) and Poweramp (Android) on the Mac.

## Why

If you've EQ'd your headphones with Peace/Equalizer APO on Windows or Poweramp on Android, you know how good a bit-perfect parametric EQ chain sounds. macOS doesn't have a first-party system EQ, and the existing third-party tools (eqMac, BlackHole+Reaper, SoundSource) either resample audio in ways that shift pitch, or use single-precision math that muddies dense multi-band cuts.

HonestEQ is my attempt at doing it right on the Mac, from scratch, with no Apple Developer fee for personal use.

<img width="1421" height="764" alt="Screenshot 2026-12-29 at 5 41 15 AM" src="https://github.com/user-attachments/assets/5222cb76-6b56-460a-b764-84bcd55066fb" />


## What it is

Four components:

- **`driver/`** — CoreAudio HAL plug-in (`HonestEQ.driver`, C). Registers a virtual output device named "HonestEQ" in System Settings.
- **`daemon/`** — Router (`honesteq-daemon`, C + C++ bridge). Reads HonestEQ's loopback, applies EQ via `libHonestEQDSP`, writes to your real output device.
- **`dsp/`** — Double-precision RBJ biquad library (C++17). Matches Equalizer APO's math bit-for-bit. 9 automated correctness tests.
- **`dsp/tools/honesteq-render`** — Offline CLI. Applies an EQ profile to a WAV file. Great for validating your profile shape.

## Status

Early alpha. **Works and I use it daily.** Not yet packaged as an installer, no GUI — configure via text profile files (Equalizer APO / Peace EQ format).

Real-world performance on the test rig:
- **~5 ms end-to-end latency at 48 kHz** (~2.7 ms at 192 kHz) — same class as Peace EQ
- **Seamless sample-rate switching** — 44.1 / 48 / 88.2 / 96 / 192 kHz transitions cleanly, no pitch shift
- **Bit-perfect pipeline** — HonestEQ auto-mirrors the output device's rate; zero resampling
- **31-band double-precision DSP** — same output as `honesteq-render`, live, system-wide

## Tested on

- **HonestEQ 0.5.0**
- **MacBook Air M5, 15-inch** (2026), 24 GB memory, 512 GB storage
- **macOS 27.3 (26C62)**. Earliest tested version is macOS Tahoe 26.5.1 (25F80).
- Built with **Xcode 27.3 (27C47)**: Swift 6.4.4, Apple clang 21.0.0
- **Sony WH-CH720N** headphones, 3.5 mm wired
- Verified end-to-end at **44.1 / 48 / 88.2 / 96 kHz**
- Supports **16 / 24 / 32-bit PCM + 32-bit float**, **mono / stereo**

Should work on any Apple Silicon Mac running macOS 14 (Sonoma) or later. The daemon and the driver are also built for Intel (fat binary), but Intel is untested.

---

## Setup

### 1. Install the build tools

Do this step only if the Xcode Command Line Tools are not installed.

```bash
xcode-select --install
```

HonestEQ needs macOS 14 (Sonoma) or later. It needs no Apple Developer account, no App Store, and no Homebrew.

### 2. Install the driver, the daemon, and the app

Get the code, and go into the `HonestEQ` folder:

```bash
git clone https://github.com/Prateek64X/HonestEQ.git
cd HonestEQ
```

**Run each command below from this `HonestEQ` folder**, the top folder of the repository. If a command says `cd: no such file or directory`, you are in a different folder. Go back to the `HonestEQ` folder and run the command again.

Install the driver. This command asks for your password one time. The sound stops for one second.

```bash
(cd driver && make && ./scripts/install.sh)
```

Install the daemon. When macOS shows a microphone dialog for "HonestEQ Audio", click **Allow**. The daemon reads only the sound of the HonestEQ device, not your microphone.

```bash
(cd daemon && make && ./scripts/install-launchd.sh)
```

Build the app:

```bash
(cd app && ./build.sh)
```

### 3. Run

From the `HonestEQ` folder:

```bash
open app/build/HonestEQ.app
```

1. In **System Settings → Sound → Output**, select **HonestEQ**. The sound of each app now goes through the EQ.
2. To add a profile, click **Import** in the app and select a file from `profiles/`, for example `sony_ch720n_neutral_sennheiser.txt`. You can also paste a profile, or move the sliders and click **New**.
3. To hear the sound without EQ, select your real device (External Headphones, MacBook Speakers) in the same Sound menu.

When you connect headphones that have EQ on, HonestEQ selects itself as the output. You can turn this off in the menu bar: **Settings → Auto-Switch Output to HonestEQ**.

---

## Build details

The Setup section builds all parts. This section gives the details of each part.

### App

```bash
cd app
./build.sh          # produces build/HonestEQ.app
swift test --build-system native   # runs the app tests
```

### Driver (the HAL plug-in)

```bash
cd driver
make                # produces build/HonestEQ.driver
./scripts/install.sh  # installs to /Library/Audio/Plug-Ins/HAL/ (sudo required, one-time)
```

`install.sh` ad-hoc signs (`codesign -s -`) so no Developer ID is required. It also runs `sudo killall -9 coreaudiod` at the end to reload the driver — you'll get ~1 second of silence, then HonestEQ appears in Sound.

### Daemon (the router)

```bash
cd daemon
make                # produces signed build/HonestEQAudio.app
make test           # permission tests; no real microphone request
./scripts/install-launchd.sh
```

Rebuild it any time the DSP or daemon code changes, then rerun the installer.
No sudo is needed for the helper. The installed executable is separate from build
artifacts. Ad-hoc signing is the default; keeping consent across changed builds
requires a stable certificate identity. See [daemon signing and permissions](daemon/README.md).

### DSP tests + offline render tool

```bash
cd dsp
make test           # runs the correctness tests (should all pass)
make tool           # builds honesteq-render CLI
```

`honesteq-render` usage:
```bash
./build/honesteq-render <profile.txt> <input.wav> <output.wav> [--start SEC] [--duration SEC]
```

Great for validating your profile against a reference — process the same WAV on Mac and on Windows (Peace EQ) and A/B them; they should sound identical.

---

## Run

While the daemon is running, HonestEQ acts as your system output.

```bash
launchctl kickstart -k "gui/$(id -u)/com.honesteq.daemon"
tail -50 /tmp/honesteq-daemon.log
```

Choose the real output device in macOS Sound Settings, then select HonestEQ.
The helper adopts the physical target and restores it on startup. Do not run a second copy of `build/honesteq-daemon` while
the LaunchAgent is loaded; a terminal launch can have different privacy attribution.

Startup log tells you what's happening:

```
HonestEQ device found (id=346)
Output device 'External Headphones' found (id=339)
Initial rates: HonestEQ = 48000.0 Hz, External Headphones = 48000.0 Hz
Daemon internal rate: 48000.0 Hz. No SRC anywhere in the pipeline.
EQ profile loaded: /Users/you/Library/Application Support/HonestEQ/active_profile.txt
  Bands: 31, Preamp: +0.00 dB
  BufferFrameSize on input AUHAL = 128 frames
  BufferFrameSize on output AUHAL = 128 frames
Live rate-following: enabled
HonestEQ daemon running — DSP active (31 bands, preamp +0.00 dB).
```

If it says "running — passthrough (no profile loaded)", add a profile (next section) and restart the daemon.

Live diagnostic stats print every 2 seconds:

```
[stats] fill=+0 u=+0 r=+96000 w=+96000 peak_in=0.28 peak_out=0.28
```

Healthy = `fill` stable, `u` (underruns) near 0, `peak_in == peak_out`.

---

## EQ Profiles

HonestEQ reads plain-text **Equalizer APO** / **Peace EQ** configuration files. Any existing Peace or AutoEq profile drops in unchanged.

### Adding a profile

The daemon reads a single active profile from:

```
~/Library/Application Support/HonestEQ/active_profile.txt
```

Copy any profile into that location and restart the daemon:

```bash
mkdir -p ~/Library/Application\ Support/HonestEQ
cp your_profile.txt ~/Library/Application\ Support/HonestEQ/active_profile.txt

# Restart daemon to load
launchctl kickstart -k "gui/$(id -u)/com.honesteq.daemon"
```

### Profile format

Same as Equalizer APO's config file:

```
Preamp: -1.5 dB
Filter 1:  ON PK Fc 20    Hz Gain -4.8 dB Q 4.32
Filter 2:  ON PK Fc 25    Hz Gain -3.9 dB Q 4.32
Filter 3:  ON PK Fc 32    Hz Gain -2.7 dB Q 4.32
Filter 4:  ON PK Fc 40    Hz Gain -2.7 dB Q 4.32
...
```

Supported filter types: `PK` (peaking), `LS` / `LSC` (low shelf), `HS` / `HSC` (high shelf), `LP` / `LPQ` (low-pass), `HP` / `HPQ` (high-pass), `NO` (notch), `BP` (band-pass), `AP` (all-pass).

Number of bands is unlimited — Peace's typical 31-band 1/3-octave format works fine.

### Sample profile included

`profiles/sony_ch720n_neutral_sennheiser.txt` — my daily-driver tuning. Diffused-field target + Sennheiser HD 600 (2020) corrections applied to the Sony CH-720N. 31 bands, Q = 4.32.

---

## Uninstall

Removes the `.driver` bundle from `/Library/Audio/Plug-Ins/HAL/` and restarts coreaudiod:

```bash
cd driver
./scripts/uninstall.sh
```

Stop the daemon with Ctrl-C in its terminal. Delete `~/Library/Application Support/HonestEQ/` to remove your saved profile.

---

## Layout

```
HonestEQ/
├── driver/       AudioServerPlugIn (C) — the virtual output device
├── daemon/       Router (C + C++ bridge) — reads loopback, EQs, writes to real device
├── dsp/          libHonestEQDSP (C++17) — RBJ biquads, DF-I, double precision
│   ├── include/
│   ├── tests/    MicroTest + Catch2-compatible correctness tests
│   └── tools/    honesteq-render offline CLI
├── profiles/     Sample Equalizer-APO-format EQ profiles
└── docs/         Product spec + technical architecture
```

---

## DSP correctness

`dsp/` ships with 9 automated tests covering:

- Peaking EQ at 0 dB gain is a bit-exact identity
- Filter gain at center frequency matches parameter to 1e-9 dB
- Low / high shelf DC / Nyquist gain matches spec
- Butterworth low-pass at Fc gives −3.01 dB
- Numerical stability of high-Q sub-bass shelves at 192 kHz
- Direct-Form-I coefficient hot-swap doesn't glitch
- Sample-rate independence at 44.1 / 48 / 192 kHz
- 31-band cascade processes cleanly

Run:
```bash
cd dsp
make test
```

---

## Troubleshooting

**No audio when I select HonestEQ:**
- Is the daemon running? It has to be running to route audio to your real output device.
- Did you give the daemon the correct output-device name? The startup log lists all devices if the name doesn't match.

**HonestEQ missing from Sound settings:**
- Reinstall the driver: `cd driver && ./scripts/install.sh`
- Or restart coreaudiod manually: `sudo killall -9 coreaudiod`

**Audio has clicks or dropouts:**
- Check daemon stats — if `underruns` grows continuously, timing is off. Usually caused by a device buffer size mismatch.
- Try switching output device rate in Audio MIDI Setup — 48 kHz is the safest default.

**Volume slider doesn't move or is greyed out:**
- Rebuild + reinstall the driver: `cd driver && make clean && make && ./scripts/install.sh` — the master-volume control lives in the driver, and any missing / stale build can leave it disabled.
- If the slider position sticks after driver reinstall, try `sudo killall -9 coreaudiod` to force a full re-registration.

**"Not accepted" warnings on install:**
- `codesign` may complain about existing signatures — usually harmless, the driver still installs. If it doesn't, check permissions on `/Library/Audio/Plug-Ins/HAL/`.

---

## Roadmap

Working:

- Virtual HAL driver
- System-wide audio routing with live rate-following
- Real-time DSP (RBJ biquads, double precision)
- Offline WAV EQ render tool
- Peace / Equalizer APO profile compatibility
- Sub-10 ms latency

Missing:

- SwiftUI app with band editor
- Menubar app (dock + menubar hybrid)
- Per-device profile auto-switching
- launchd plist for auto-start at login
- Signed + notarized installer

---

## Version

The file `VERSION` at the top of the repository holds the version of HonestEQ. It is the only place where the number is written.

- The build of the app, the daemon, and the driver writes this number into the `Info.plist` of each bundle. macOS shows it from there.
- The app reads the number from its bundle. It writes the number into each profile that it saves (`HonestEQ version: ...`).
- To make a release, change the number in `VERSION`, build, and make a git tag with the same number: `git tag v0.5.0`.

## License

TBD — likely MIT or BSD-2-Clause. If you want to build on this before I settle on a license, open an issue.
