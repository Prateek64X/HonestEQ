# HonestEQ — AudioServerPlugIn (HAL plugin)

User-space virtual audio device for macOS. Built as a CFPlugIn bundle (`HonestEQ.driver`), installed into `/Library/Audio/Plug-Ins/HAL/`, and loaded by `coreaudiod` at next restart.

When loaded, it registers a virtual output device named "HonestEQ" that the user selects as their default system output. The driver copies the audio of all apps to a ring buffer. The daemon reads it, applies the EQ, and plays it on the real output device.

## Build & install (personal use, ad-hoc signed — $0)

```bash
cd driver
make            # builds HonestEQ.driver bundle
./scripts/install.sh    # installs to /Library/Audio/Plug-Ins/HAL/ and restarts coreaudiod (needs sudo, once)
```

After install, open System Settings → Sound → Output. You should see "HonestEQ" as an output choice.

## Uninstall

```bash
./scripts/uninstall.sh
```

## Architecture

Single C file (`HonestEQDriver.c`) implementing `AudioServerPlugInDriverInterface`. Bundle metadata in `Info.plist`. No Swift in the driver layer — C keeps the dispatch table simple and the build dependency-free.

The driver also has an input stream, which gives the daemon the audio from the ring buffer. The daemon sends the name of the real device through a custom property, and the driver shows it in its own name. See [How it works](../docs/how-it-works.md).
