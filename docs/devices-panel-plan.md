# HonestEQ: default profiles and the Devices panel

Date: 2026-12-29. Status: built on 2026-12-29. The check on the screen is not done.

Scope: the app only. The daemon and the HAL driver do not change, and a reinstall of the daemon is not necessary.

## Model: default profile and selected profile

The device is on top. Each device has exactly one default profile.
One profile can be the default of many devices.

| | Default profile | Selected profile |
|---|---|---|
| What it is | The profile that a device comes back to. | The profile in the dropdown. The user hears it now. |
| Where it is saved | For each device, in `DeviceProfiles.plist`. | It is not saved for a device. |
| How it changes | The user clicks the star. | The user selects a profile in the dropdown. |
| After unplug and plug | The daemon applies it again. | The app forgets it and shows the default. |

Example: `External Headphones` and `MacBook Air Speakers` can have the same profile as their default.

## Files

There are two files, and the plan keeps the two files.

| File | Contents | Key |
|---|---|---|
| `Profiles/<name>.txt` | The EQ curve: the preamp and the bands. | One file for each profile. |
| `DeviceProfiles.plist` | For each device: `profile` (the default profile) and `enabled` (EQ on or off). | One entry for each device. |

A profile file holds no device data. Thus the user can send a profile file to a different computer.
The default of a device stays in `DeviceProfiles.plist` on this Mac.

## Behavior

### 1. The dropdown selects a profile

- The app loads the profile, and the user hears it.
- The default of the device does not change.
- The dropdown shows "(Default)" before the name when the selected profile is the default of the current device.
- In the list, the default of the current device has the text "(Default)" after its name.

### 2. The star sets the default

The star is on the left of the dropdown.

| Star | Meaning | Click |
|---|---|---|
| Filled, yellow | The selected profile is the default of the current device. | No action. |
| Not filled | The selected profile is not the default. The user only listens to it. | The selected profile becomes the default of the current device. |

The star does not change EQ on or off for the device.
The star is disabled when there is no current device, or when the selected profile is not a saved file.

### 3. The panel lists the real devices

The list has two sources:

- The output devices that macOS reports now. `HonestEQ` itself is not in the list.
- The devices in `DeviceProfiles.plist` that are not connected now. The panel shows them dimmed, with the text "Not connected".

Each row shows the default profile of the device ("Default: <name>", or "No default profile").
The panel marks the device that the daemon routes to as "Current output".

### 4. A switch turns EQ on or off for a device

| Action | Change in the file |
|---|---|
| Switch on | `enabled` becomes true. The default profile stays. |
| Switch on, and the device has no default | `enabled` becomes true, and the selected profile becomes the default. |
| Switch off | `enabled` becomes false. The default profile stays. |

The app writes the file atomically and keeps entries that it does not show.

### 5. The icons and the sound update after a save

- The "Applicable devices" icons show the devices that have EQ on and the selected profile as their default.
- If the device is the current output, the EQ goes on or off in less than one second.
- The daemon reads the file again at the next plug or unplug. Thus the automatic output selection uses the new state.

### 6. A new profile becomes the default

When the user creates a profile, the app selects it.
If the current device has EQ on, the new profile also becomes the default of that device.

## Example with three profiles for the headphones

1. The user connects the headphones. The daemon selects `HonestEQ` and applies profile 1, the default. The star is filled.
2. The user selects profile 2 in the dropdown. The user hears profile 2. The star is not filled.
3. The user disconnects the headphones, then connects them again. The daemon applies profile 1 again.
4. The user selects profile 3 and clicks the star. Profile 3 is now the default of the headphones.
5. The user disconnects the headphones, then connects them again. The daemon applies profile 3.

## Changes

| File | Change |
|---|---|
| `Model/OutputDevice.swift` (new) | `OutputDevices` reads the output devices from Core Audio and listens for a change of the device list. `DeviceProfilesFile` holds the two rules: `settingDefault()` for the star and `settingEnabled()` for a switch. |
| `AppState.swift` | Holds the device list. Adds `setDevice(_:enabled:)` and `makeSelectedProfileDefault()`, which write `DeviceProfiles.plist`. Adds `panelDevices`, `applicableDevices`, `currentDeviceDefault`, and `isSelectedProfileDefault`. |
| `AppState.swift`: `loadActiveProfileFromDisk()` | The selected profile name is always a file name in `Profiles/`. |
| `Views/DevicesSidebar.swift` | Removes the hardcoded list. Shows the real list, the default profile of each device, and the EQ switch. |
| `Views/ProfileSection.swift` | Adds the star button and the "(Default)" texts. The "Applicable devices" icons use the selected profile. |
| `Tests/HonestEQTests/` (new), `Package.swift` | Tests for the two file rules and for the device list. |

## Limits

- The file identifies a device by its name. Two devices with the same name share one entry. This is the contract of the daemon today.
- The star and a switch do not change the macOS output selection. The automatic selection runs only at a plug or unplug.
- The icon comes from the device name, as today. Icons by device type, and a badge for equal icons, are a different change.
- The red dot does not show when the user selects a bare device with EQ on as the system output.
- If the user deletes a profile file by hand, the entry of a device continues to name that profile. The daemon then plays that device flat.

## Verification

| Check | Result |
|---|---|
| The app builds | Passed on 2026-12-29. |
| The file rules | Passed. `swift test --build-system native` in `app/` covers the star, switch on, switch off, one profile for two devices, and unknown keys. |
| The device list | Passed. The same test run reads the real devices of this Mac: `MacBook Air Speakers`, without `HonestEQ`. |
| The saved file after a real star or switch action | Pending. Do `plutil -p` on `DeviceProfiles.plist` after the action. |
| The star, the panel, the icons, and the sound | Pending. Only the user can do this check, with the example above. |
