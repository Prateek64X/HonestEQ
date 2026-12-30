# Profile files

A profile is a plain `.txt` file. HonestEQ reads two formats, and always saves the first one.

| Format | Band line |
|---|---|
| Peace / Equalizer APO / AutoEq | `Filter 1: ON PK Fc 32 Hz Gain 5 dB Q 0.71` |
| HonestEQ short form | `band 1: 32 hz, gain 5 db, q 0.71` |

A saved profile:

```text
Name: Test profile Bass
HonestEQ version: 0.5.1
Date: 2026-12-30

Preamp: -5.5 dB

Filter 1: ON PK Fc 32 Hz Gain 5 dB Q 0.71
Filter 2: ON PK Fc 64 Hz Gain 4 dB Q 1.41
```

The `Name`, `HonestEQ version`, and `Date` lines are optional. Equalizer APO ignores lines that it does not know.

## Rules

- Upper case and lower case are equal. Spaces, tabs, and commas divide the values.
- The number after `Filter` or `band` is only a label.
- A band needs a frequency. Without Q, it gets Q 1.41, or 0.71 for a shelf.
- In the short form, a band is on and is a peak, unless the line says something else.
- `BW Oct 1.5` is the bandwidth in octaves. HonestEQ converts it to Q.
- Only the correct unit can follow a number: `64Hz` is correct. A line with a typing mistake, such as `4.32b`, is ignored.
- Lines that start with `#` are comments. Comments above the first band stay in the file after a save. Comments between bands do not.
- The number of bands has no limit in a file or with the **+** button. The "Bands" box accepts up to 255.

Known types: `PK`, `PEQ`, `LS`, `LSC`, `HS`, `HSC`, `LP`, `LPQ`, `HP`, `HPQ`, `NO`, `BP`, `AP`. The daemon plays all of them as peaks. The type stays in the file.

## Paste and Import

- HonestEQ finds the format from the text, not from the file name.
- The name comes from the `Name` line. For a file without one, it is the file name.
- Import adds a number if the name is already there: "Name 2".
- The dialog, or a message after an import, tells you how many lines were ignored.
- Import does not change the file that you select. It saves a copy.
- Import reads one file at a time, up to 1 MB.

Not supported: Peace preset files (`.peace`), `GraphicEQ:` configs, and commands such as `Channel:` and `Include:`.

## In the code

Two readers have the same rules, and must stay equal:

- `app/Sources/HonestEQ/Model/ProfileFormat.swift`
- `dsp/include/honesteq/PeaceConfig.hpp`

To accept a new spelling, add it to both, and to the samples in the tests of both.

## Included profiles

| File in `profiles/` | Use |
|---|---|
| `sony_ch720n_neutral_sennheiser.txt` | Daily tuning for the Sony WH-CH720N. Diffuse-field target with Sennheiser HD 600 (2020) corrections. |
| `sony_ch720n_neutral.txt` | The same headphones, without the HD 600 corrections. |
| `flat.txt` | No EQ, at a matched volume. For comparison. |
| `test_lowpass_250.txt` | Bass only. Use it to make sure that the EQ works. |
