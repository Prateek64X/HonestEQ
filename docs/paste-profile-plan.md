# HonestEQ: profile file formats, Paste Profile, and Import Profile

Date: 2026-12-29. Status: built on 2026-12-29. The check on the screen is not done.

Scope: the app, and the profile reader of the daemon. The HAL driver does not change.

## The two formats

A profile is a plain text file with the extension `.txt`.
HonestEQ reads two formats. It always saves the Peace format.

| Format | For what | Band line |
|---|---|---|
| Peace / Equalizer APO / AutoEq | The format that HonestEQ saves. Peace and Equalizer APO read it. | `Filter 1: ON PK Fc 32 Hz Gain 5 dB Q 0.71` |
| HonestEQ profile | A short form that a person can type quickly. Only HonestEQ reads it. | `band 1: 32 hz, gain 5 db, q 0.71` |

When a text in the HonestEQ format comes in (Paste, Import, or a file in the profiles folder), the app reads it.
When the app saves, it writes the Peace format. Thus each saved profile opens in Peace.

### Lines that the two formats share

| Line | Rule |
|---|---|
| `Name: Test profile Bass` | Optional. The name that the app shows. |
| `HonestEQ version: 0.5.0` | Optional. If the line is not there, the app reads the file as the current version. The app writes its own version at each save. |
| `Date: 2026-12-29` | Optional. The app writes the date of the save. |
| `Preamp: -5.5 dB` | The preamp. |
| `# ...` | A comment. Comment lines above the first band stay in the file as notes. |

Peace and Equalizer APO do not know the `Name`, `HonestEQ version`, and `Date` lines. They ignore lines that they do not know.

An older HonestEQ profile has its name as the first comment line (`# Name of the profile`). The app continues to read that. `# Name: ...` is also read as the name.

### Rules for the two formats

- Upper case and lower case are equal: `preamp: -5.5 db` is correct.
- Spaces, tabs, and commas divide the values.
- A band line can start with `Filter` or `Band`. The number after the word is only a label.
- In the short form, a band without `ON` or `OFF` is on. A band without a type is a peaking band.
- The number before `hz` is the frequency. The number before `db` is the gain. `Fc` and `Gain` are optional words.
- A band must have a frequency. A band without Q gets Q 1.41 (0.71 for a shelf).
- `BW Oct 1.5` gives the bandwidth in octaves. The reader converts it to Q.
- After a number, only its unit is permitted: `64Hz` and `4dB` are correct. If a number has other letters (`4.32b`, `3.1l2`), the reader ignores the full line and counts it. It does not read a part of the number.

### Examples

Peace format, as the app saves it:

```text
Name: Test profile Bass
HonestEQ version: 0.5.0
Date: 2026-12-29

Preamp: -5.5 dB

Filter 1: ON PK Fc 32 Hz Gain 5 dB Q 0.71
Filter 2: ON PK Fc 64 Hz Gain 4 dB Q 1.41
```

HonestEQ format, written by hand:

```text
name: test profile bass
preamp: -5.5 db

band 1: 32 hz, gain 5 db, q 0.71
band 2: 64 hz, gain 4 db, q 1.41
```

## Where the formats are defined

| File | Contents |
|---|---|
| `app/Sources/HonestEQ/Model/ProfileFormat.swift` | `ProfileFormat`: the list of formats, with the name, the description, the extension, and the paste example of each. `ProfileKeys`: the tables of accepted keys, type codes, and units. `ProfileText`: the reader for the two formats, and the writer of the top lines. `ImportedProfile`: the detection and the refusals for Paste and Import. |
| `dsp/include/honesteq/PeaceConfig.hpp` | The reader of the daemon, with the same rules in C++. |

To accept a new spelling, add one line to a table in each of the two files, and to the samples in the tests.
To add a new format, add a case to `ProfileFormat` and its rules to the two readers. The Paste dialog and the file picker show the new format automatically.

### Detection

The app detects the format from the contents of the text, not from the file name.

| Contents | Result |
|---|---|
| All band lines have `ON` or `OFF` and a type code | Peace format |
| One or more band lines start with `band`, or have no `ON`/`OFF`, or have no type code | HonestEQ format |
| No band line that the app can read | Not a profile. See the refusals. |

The file name is used only as the name of the profile when the file has no `Name` line.

### Refusals

| Text | Message |
|---|---|
| A `GraphicEQ:` line and no band lines | GraphicEQ is not supported, because HonestEQ uses parametric bands. |
| A Peace preset file (`.peace`), which has `[Section]` and `key=value` lines | Not supported. The layout of this file type was not confirmed. |
| No band line | No profile found. |

### Lines that the reader ignores

- A band line with a type that HonestEQ does not have. The app and the daemon ignore it.
- A band line without a frequency.
- Other commands: `Channel:`, `Include:`, `Device:`, and more.

Paste and Import give the number of ignored lines.

## How the daemon applies a profile

The daemon applies each band as a peaking filter (`PK`). A band with a different type, for example `LS` or `HS`, keeps its type in the profile file, but the sound is that of a peak with the same frequency, gain, and Q.
Thus a profile with shelves does not sound the same as in Peace.

## Paste Profile

The Paste button in the profile row opens a dialog. From top to bottom:

1. Title: "Paste Profile".
2. File type: a dropdown with the two formats. Each entry shows the name and the extension, for example "HonestEQ profile (.txt)". One line below it describes the selected format.
3. Text box. When the box is empty, it shows a prompt and an example of the selected format: the top lines, the first two bands, a line with "...", and the last band.
4. Result line: the number of bands and the preamp, and the number of ignored lines. If the text is not a profile, the line gives the reason in red.
5. Name field, and below it the file name that the app will use.
6. Buttons: "Paste from Clipboard", "Cancel", "Add Profile".

When the user pastes, the app selects the format in the dropdown and puts the name of the profile in the name field.
This occurs only on a paste, that is, when many characters arrive at one time. When the user types, the dropdown does not change.
One reader reads the two formats. Thus the dropdown shows what the text is and how to write it. It does not change how the app reads the text.

## Import Profile

The Import button in the profile row opens the macOS file picker.
Below the file list, the picker has a "File type" menu: "All supported (.txt)", one entry for each format, and "All files".
The two formats have the same extension. Thus the menu does not change which text files the user can select.

After the user selects a file:

1. The app refuses a file that is larger than 1 MB, or that is not text.
2. The app reads the file with the same reader as the Paste dialog, and refuses the same texts.
3. The name comes from the `Name` line, or from the file name. If a profile with that name is already there, the app adds a number: "Name 2", "Name 3".
4. The app writes a copy in the Peace format to `Profiles/<safe file name>.txt`. The file that the user selected does not change.
5. If the app ignored lines, a message gives their number.

## What happens to a new profile

New Profile, Paste, and Import use the same rule:

1. The app selects the new profile. The user hears it.
2. The new profile becomes the default of the current device, if that device has EQ on or has no default.

Unsaved changes in the editor go away, as they do when the user selects a different profile.

## Folders and files

Source files:

| File | Change |
|---|---|
| `app/Sources/HonestEQ/Model/ProfileFormat.swift` (new) | The formats, the key tables, the reader, and the import checks. |
| `app/Sources/HonestEQ/Model/Profile.swift` | Writes the Peace format. The reading goes through `ProfileText`. |
| `app/Sources/HonestEQ/Model/Band.swift` | `FilterType` gets its type codes from `ProfileKeys`. |
| `app/Sources/HonestEQ/Views/PasteProfileSheet.swift` (new) | The Paste dialog. |
| `app/Sources/HonestEQ/Views/ImportProfilePanel.swift` (new) | The file picker with the "File type" menu. |
| `app/Sources/HonestEQ/Views/ProfileSection.swift` | The Paste and Import buttons. |
| `app/Sources/HonestEQ/AppState.swift` | `addImportedProfile()` writes the file. `importProfile(from:)` reads and checks a file. Save writes the `Name`, `HonestEQ version`, and `Date` lines. |
| `dsp/include/honesteq/PeaceConfig.hpp` | The reader of the daemon reads the two formats. |
| `daemon/EqBridge.cpp` | Applies each band as a peaking filter. |
| `daemon/Makefile` | The daemon now builds again when a file of the DSP library changes. |
| `app/Tests/HonestEQTests/ImportedProfileTests.swift` (new) | Tests for the two formats, the detection, the refusals, the examples, and the names for Import. |
| `dsp/tests/test_biquad.cpp` | The same samples, for the reader of the daemon. |
| `daemon/tests/test_eq_bridge.cpp` (new) | The sound of a band, for the two formats and for a shelf type. |

Data files, in `~/Library/Application Support/HonestEQ/`:

| File | Effect |
|---|---|
| `Profiles/<safe file name>.txt` | New file for a pasted or imported profile, in the Peace format. |
| `active_profile.txt` | The app writes the selected profile here for the daemon, as for each selection. |
| `DeviceProfiles.plist` | Changes only if the new profile becomes the default of the current device. |

## Limits

- The app does not read a Peace preset file (`.peace`) or a `GraphicEQ:` config.
- Peace and Equalizer APO do not read the HonestEQ short form. They read what HonestEQ saves.
- The behavior of the Peace import with the `Name`, `HonestEQ version`, and `Date` lines is not confirmed. A check on Windows is necessary.
- Comment lines between the band lines do not stay in the file after a save.
- A shelf filter with a slope in dB (`LS 6 dB`) gets the default Q.
- Import reads one file at a time.
- The daemon writes its own flat "EQ off" file with the old first comment line. The app continues to read that line.

## Verification

| Check | Result |
|---|---|
| The app builds | Passed on 2026-12-29. |
| The two formats, the detection, the refusals, the examples | Passed. `swift test --build-system native` in `app/`, 14 tests. |
| The reader of the daemon, with the same samples | Passed. The tests in `dsp/tests/test_biquad.cpp`, 12 tests. |
| The sound of a band in the two formats | Passed. `make test` in `daemon/`. |
| The installed daemon is the new build | Passed. The checksum of the installed file is equal to that of the build. |
| The dialogs, a real paste, a real import, and the sound | Pending. Only the user can do this check. |
| A saved profile in Peace on Windows | Pending. |
