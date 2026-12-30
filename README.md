# HonestEQ

## About

HonestEQ is a system-wide parametric equalizer for macOS. It brings the sound quality of Peace EQ (Windows) and Poweramp (Android) to the Mac, without resampling or pitch shift.

Early alpha, version 0.5.1. **It works, and I use it daily.** Tested on a MacBook Air M5 with macOS 27.3 and wired Sony WH-CH720N headphones.

<img width="1471" height="764" alt="Screenshot 2026-12-30 at 5 57 28 AM" src="https://github.com/user-attachments/assets/9c7898f3-dcda-41d5-9ba1-06dd4d4502d8" />

## Major features

- **Low latency:** about 5 ms at 48 kHz.
- **Auto-switch:** connect headphones that have EQ on, and HonestEQ selects itself and loads their profile.
- **A profile for each device:** headphones and speakers each keep their own.
- **Paste and import:** paste a profile, or import a `.txt` file.
- **Peace files:** reads and saves the Peace / Equalizer APO format. Each band plays as a peak filter, so profiles with shelf filters sound different.
- **Unlimited bands:** each with its own frequency, gain, and Q.
- **No resampling:** follows your device from 44.1 to 192 kHz.
- **64-bit EQ:** double-precision filters, as in Equalizer APO.
- **Live editing:** move a slider and hear the change.

## Setup

You need macOS 14 (Sonoma) or later on Apple Silicon, and **Xcode 26 or later** from the App Store. Open Xcode one time before you start. You do not need an Apple Developer account.

**1. Get the code.** Run all the commands below from this folder.

```bash
git clone https://github.com/Prateek64X/HonestEQ.git
cd HonestEQ
```

**2. Install the driver.** It asks for your password. The sound stops for one second.

```bash
(cd driver && make && ./scripts/install.sh)
```

**3. Install the daemon.** When macOS asks for the microphone for "HonestEQ Audio", click **Allow**. It reads only the sound of the HonestEQ device, not your microphone.

```bash
(cd daemon && make && ./scripts/install-launchd.sh)
```

**4. Build and open the app.**

```bash
(cd app && ./build.sh)
open app/build/HonestEQ.app
```

**5. Turn on the EQ.** In **System Settings → Sound → Output**, select your headphones, then select **HonestEQ**.

**6. Add a profile.** In the app, click **Import** and select a file from `profiles/`, or click **Paste**.

To turn off auto-switch, use the menu bar: **Settings → Auto-Switch Output to HonestEQ**.

**Update:** run `git pull`, then do steps 2 to 4 again.

**Uninstall:** run these two commands. Without `--keep-profiles`, your saved profiles are deleted too.

```bash
./daemon/scripts/uninstall-launchd.sh --keep-profiles
./driver/scripts/uninstall.sh
```

## Troubleshooting

Do these steps in order. Stop when the problem is gone.

**1. HonestEQ is not in the Sound settings.** Restart Core Audio. If that does not help, do Setup step 2 again.

```bash
sudo killall -9 coreaudiod
```

**2. There is no sound.** Restart the daemon and read its log.

```bash
launchctl kickstart -k "gui/$(id -u)/com.honesteq.daemon"
tail -50 /tmp/honesteq-daemon.log
```

If the log says that microphone access is not available, turn on **HonestEQ Audio** in **System Settings → Privacy & Security → Microphone**, and restart the daemon again.

**3. There is sound, but no EQ.** Look at the light in the EQ switch. Green is on and red is off. Orange means that EQ is off for this device: open the Devices panel, turn the device on, and click **Save**.

**4. There are clicks or dropouts.** Set your device to 48 kHz in Audio MIDI Setup.

**5. The volume slider is gray, or the device name is wrong.** Do Setup steps 2 and 3 again.

## Folder structure & code

```
HonestEQ/
├── app/        The app (SwiftUI): edits profiles and device settings
├── daemon/     The router (C, C++): applies the EQ, plays on your device
├── driver/     The virtual "HonestEQ" output device (C)
├── dsp/        The EQ library (C++17), its tests, and an offline render tool
├── profiles/   Ready-made profiles
└── docs/       The details
```

- [How it works](docs/how-it-works.md): the design, files, tests, known limits, and roadmap
- [Devices](docs/devices.md): default profiles and the auto-switch rules
- [Profiles](docs/profiles.md): file formats, paste, and import

License: [GPL-3.0](LICENSE)
