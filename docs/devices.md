# Devices and auto-switch

## Default profile and selected profile

| | Default profile | Selected profile |
|---|---|---|
| What it is | The profile that a device comes back to. | The profile in the dropdown. You hear it now. |
| Saved | For each device, in `DeviceProfiles.plist`. | Not saved for a device. |
| How it changes | Click the star, or turn the device on in a profile and save. | Select a profile in the dropdown. |
| After you connect the device again | The daemon loads it. | The app goes back to the default. |

A device has one default profile. One profile can be the default of many devices.

## Device switches

Each profile has its own switch for each device. You hear a change immediately. It is saved when you click **Save**, and lost when you select a different profile.

| Action, then Save | Result |
|---|---|
| Turn a device on | This profile becomes the default of the device. |
| Turn a device off in a profile that is not its default | The default stays. |
| Turn a device off in its default profile | A different profile that has the device on becomes the default. If there is none, the device plays without EQ. |

The star does the same as "turn on, then Save" for the device that plays now.

If the current device is off in the selected profile, the EQ is on **standby** and the sound is flat.

A new, pasted, or imported profile starts with the switches on the screen. It becomes the default of the current device if that device has EQ on, or is new to HonestEQ.

If you delete a profile, the profile before it in the list becomes the default of its devices. The file goes to the Trash.

## Auto-switch

The rules apply when **Settings → Auto-Switch Output to HonestEQ** is on. It is on by default.

| Event | EQ of the new device | Result |
|---|---|---|
| You connect or disconnect a device | On | HonestEQ is selected, and plays on the new device. |
| You connect or disconnect a device | Off | The new device is selected. |
| You select a device in the Sound menu | On or off | HonestEQ does not change your selection. |

macOS does not switch the output by itself while HonestEQ is selected, because a virtual device never goes away. In that case the daemon first selects the real device, and then HonestEQ again if the device has EQ on. For a new device, it does this only if the device has EQ on.

macOS does not tell who changed the output. A change within 3 seconds of a device that appears or disappears counts as automatic. The limit is `HONESTEQ_SYSTEM_SWITCH_WINDOW_NS` in `daemon/OutputFallback.h`.

When a device disconnects, the daemon plays on the built-in speakers. When the device comes back, the daemon returns to it.

With the setting off, the daemon does not change the macOS selection. It only changes the device that HonestEQ plays on.

## The file

`~/Library/Application Support/HonestEQ/DeviceProfiles.plist` has one entry for each device name:

| Key | Contents |
|---|---|
| `profile` | The default profile: a file name in `Profiles/`, without `.txt`. |
| `enabled` | EQ on or off in the default profile. |
| `eqByProfile` | EQ on or off in each profile. Only the app reads it. |

The app keeps `enabled` equal to the value of the default profile in `eqByProfile`. The rules are in `DeviceProfilesFile` in `app/Sources/HonestEQ/Model/OutputDevice.swift`.

The setting for auto-switch is the key `autoSwitchOutput` in the defaults domain `com.honesteq.audio`. The daemon reads it on each change, without a restart.
