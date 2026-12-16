# The Ting mic

Hardware reference for the Teenage Engineering EP-2350 "Ting" as Tinktone uses it: a voice and button input device for AI coding agents. Why the buttons are tones is recorded in [ADR 1](adr/0001-detect-mic-buttons-as-audio-tones.md). What each pin of its chip does is in [The mic's pins](mic-pins.md).
Authoritative source: the on-device `readme.pdf` (TINGDISK), cross-checked with TE web docs. USB disk and file layout verified 2026-12-16.

---

## TL;DR

1. **The mic is NOT a USB audio interface.** Its USB-C port only does **power + file management** (mounts as a disk; for example, `/Volumes/FX MIC DISK` or `/Volumes/TINGDISK`). Audio does **not** travel over USB.
2. **Audio reaches the Mac via the analog line-out → Ugreen USB adapter.** A C-Media adapter shows up in macOS as **`USB Audio Device`** (1 input channel, 48 kHz).
3. **The buttons send NO data to the computer.** Orange/green/white buttons + the handle are *purely on-device* — no HID, MIDI, or keyboard. There is no data channel for button state.
   - ⇒ "press a button to approve (send Enter)" **cannot be wired directly.** It must be **inferred from the audio stream**: assign a button a distinct tone via `config.json` sample, detect that tone in the capture, synthesize the keystroke. See [ADR 1](adr/0001-detect-mic-buttons-as-audio-tones.md).
4. **The mic is only live while the handle is pushed.** Pushing the handle powers on AND enables the microphone (walkie-talkie push-to-talk behavior). Releasing → (battery) power-save after 5 min, off after 20 min; on USB it stays powered.
5. **Customization = drop `config.json` + `1.wav`..`4.wav` onto TINGDISK, then RESTART the unit.** Changes are NOT picked up live — you must power-cycle (button above USB-C off, push handle on).

---

## Hardware overview

| Spec | Value |
|---|---|
| Form factor | Handheld mic, walkie-talkie style |
| Dimensions / weight | 88 × 56 × 16 mm, 100 g |
| MCU | **RP2350** (runs MicroPython internally; UF2 bootloader) |
| Audio out | **Stereo line output**, 2 VRMS / 8 dBu — designed for RIDDIM or a mixer, **NOT headphones** |
| Volume | Round **green trim pot under the lower lid** |
| SNR | 98 dBA |
| Power | 2× AAA **or** USB-C (5 V ≥ 1 A). USB power overrides batteries; batteries are NOT charged |
| Power save (battery) | Power-save 5 min after handle release; off after 20 min; low-batt = blinking LED |
| Power (USB) | Stays on until cable pulled |
| Storage | ~1 MB user space on TINGDISK |

### Controls
- **Handle (squeeze)** — push to power on **and to enable the mic**. Handle **position (0–100%) modulates an effect parameter** (which one is preset-defined). Continuous control, not a clean digital button.
- **Mode button (orange)** — selects voice/effect preset position: **`[ clean, echo, echo+spring, pixie, robot ]`** (clean + 4 effect presets). **4 mode LEDs** show the position; position 0 (clean) = **no mode LED lit**.
- **Slot button (green)** — selects sample slot: factory **`[ siren, alarm, gunshot, monkey boy ]`** (4 slots; replaceable). **4 slot LEDs** show the selection.
- **Execute button (white)** — plays the selected sample.
- **Shake (accelerometer)** — temporarily modifies the effect; behavior is preset-dependent.

> **Tinktone uses the mode button to switch modes.** The mode button has five positions: no
> LED ("no effect") and the four mode LEDs, which hold the presets `pos` 0–3 of `config.json`.
> With no effect the mic plays the tone files unchanged. Tinktone's files are three semitones
> below mode A, and Tinktone hears them as **mode off**: no key is sent, and dictation goes
> on. `ting-config/config.json` ships a `SAMPLE`-only preset for each LED, alternating:
>
> | Mode LED | Preset pitch | Tones (slots 1–4) |
> |---|---|---|
> | none | no effect | 1261, 1934, 2607, 3279 Hz: mode off |
> | 1st, 3rd | +3 | 1500, 2300, 3100, 3900 Hz: **mode A** |
> | 2nd, 4th | +13.5 | 2751, 4218, 5685, 7153 Hz: **mode B** |
>
> Each press of the mode button between LED 1 and 4 switches between A and B. The firmware takes
> no preset `pos` 4: a preset there made the 4th LED play only a click and left the mic
> confused until it was restarted (seen 2026-12-16). Mode A and B were validated on hardware
> 2026-06-27: all 8 tones clean and on-nominal (≤ +9 Hz), top ~7153 Hz survives the resampler.
> Why the files sit below mode A is recorded in [ADR 7](adr/0007-turn-the-buttons-off-with-no-mode-led.md).

> Mode and Slot respond only while the handle is released, and Execute plays only while it is
> squeezed (seen 2026-12-16). So: release, press Mode or Slot, squeeze, press Execute.

> All of the above only affect the **audio at the line-out**. None are exposed to the host as input events.

---

## Connectivity model (important)

```
                 ┌─────────────────────────────┐
   USB-C ───────▶│ Power (5V/1A) + TINGDISK     │   files only — NO audio, NO button data
                 │ mass storage when powered on │
   EP-2350 Ting  └─────────────────────────────┘
        │
        │ stereo line-out (analog, post-effects, 2 VRMS)
        ▼
   ┌──────────────────┐   USB    ┌──────────────┐
   │ Ugreen USB audio │ ───────▶ │ macOS input  │  "USB Audio Device" (C-Media)
   │ adapter (C-Media)│          │ CoreAudio    │   1 in ch, 48 kHz
   └──────────────────┘          └──────────────┘
```

- **Edit config/samples:** USB-C + power on → the mic disk mounts. Then **restart unit** to apply.
- **Capture voice:** read the `USB Audio Device` input (the Ugreen). Mic only passes audio while handle is pushed.
- Both cables can be connected at once (USB-C for power/files, line-out→Ugreen for audio).

### USB disk identification

Firmware 1.0.9 mounts as FX MIC DISK on the tested EP-2350. Tinktone
checks the USB hardware identity and requires one writable mic disk.
The disk name can vary. The installer copies `config.json` and `1.wav`
through `4.wav` to the root, matching the paths in the configuration.
Factory files such as `4_.wav` and older `samples/` folders are left alone.

### Verified (2026-06-27)
- `/Volumes/TINGDISK` mounts when powered on. Default contents: `1_.wav` (factory sample), `readme.pdf`, `System Volume Information/`. **No `config.json` by default — you create it.**
- Factory `1_.wav`: PCM s16le, **16 kHz, stereo, 16-bit, 6.41 s, 410 KB**.

---

## `config.json` — authoritative schema (from on-device readme)

Create `config.json` at TINGDISK root. It **overrides presets and selects which samples play**. Strict JSON (parsing errors will fail to load). Uninitialized parameters use defaults.

**Recovery:** if a config is so extreme the unit won't start, **hold green + white while powering on**, then fix the file.
**Apply changes:** samples/config are read only at boot — power off (button above USB-C) and push handle to restart.

### Official example
```jsonc
{
  "name": "We count from zero",
  "samples": [
    { "pos": 1, "file": "samples/whistle1.wav", "playmode": "oneshot" },
    { "pos": 0, "file": "live1/loop.wav",        "playmode": "startstop" },
    { "file": "horn.wav",                         "playmode": "hold" },
    { "file": "live1/shottis.wav",                "playmode": "oneshot" }
  ],
  "presets": [
    {
      "pos": 0,
      "list": [
        { "effect": "HARMONY", "pitch": 2.0, "BUS": 2 },
        { "effect": "REVERB",  "time": 0.1, "dry-level": 1.0 },
        { "effect": "DELAY",   "time": 0.5, "dry-level": 0.0, "echo": 0.5, "BUS": 1 },
        { "effect": "SAMPLE",  "speed": 1.0 }
      ],
      "handle":  { "row": 1, "param": "time", "depth": 0.6 },
      "shake":   { "row": 2, "param": "echo", "depth": 1.0 },
      "lfo":     { "row": 3, "param": "echo", "depth": 1.0, "mpy": 1.0, "shape": "random", "phase": 0, "speed": 4.0 },
      "trigger": { "row": 3 }
    },
    {
      "pos": 2,
      "list": [
        { "effect": "HARMONY", "pitch": 2.0 },
        { "effect": "SAMPLE",  "speed": 2.0 },
        { "effect": "REVERB",  "time": 1.0, "spring": 0.5 },
        { "effect": "DELAY",   "time": 0.1, "echo": 0.5 }
      ],
      "handle":  { "row": 2, "param": "pitch", "depth": -0.2 },
      "trigger": { "row": 1 }
    }
  ]
}
```
> (The readme's `lfo` line has a typo — `"speed", 4.0` should be `"speed": 4.0`. Use a colon.)

### Field reference
- **`name`** — pack name (string).
- **`samples[]`** — `pos` (0-indexed slot, optional → defaults to array order), `file` (path on TINGDISK, subdirs OK e.g. `samples/`, `live1/`), `playmode`: `"oneshot"` | `"hold"` | `"startstop"`.
- **`presets[]`** — one per orange-button slot:
  - `pos` — slot index (which orange position this preset occupies).
  - `list[]` — effect chain in order. Each: `{ "effect": <TYPE>, <params…>, "BUS": 1|2 }`. `BUS` is optional routing. **Use `DELAY`, `REVERB`, `HARMONY`, `SSB` at most once per chain.**
  - `handle` / `shake` / `lfo` — modulation: `row` (0-indexed effect in `list`), `param` (param name on that effect), `depth`. `lfo` adds `mpy`, `shape`, `phase`, `speed`.
  - `trigger` — `{ "row": N }` = which effect row responds to sample playback.

### Effects & parameter ranges (10 effects)
| Effect | Parameters (range) |
|---|---|
| **BALANCE** | balance [0.0, 1.0] |
| **DELAY** | time [0.0, 1.2], lowpass-cutoff [0,1], highpass-cutoff [0,1], wet-level [0,1], dry-level [0,1], echo [0,1], cross-feed [0,1], balance [0,1] |
| **DIST** | amount [0.0, 40.0], highpass-cutoff [0,1], lowpass-cutoff [0,1], mix [0,1] |
| **HARMONY** | dry-level [0,1], pitch [0.50, 2.0] |
| **HIGHPASS** | cutoff [0.0, 1.0] |
| **LOWPASS** | cutoff [0.0, 1.0] |
| **SAMPLE** | speed [0.0, 4.0], pitch [-24.0, 24.0], level [0,1], balance [0,1] |
| **REVERB** | dry-level [0,1], wet-level [0,1], time [0,1], spring-mix [0,1], highpass-cutoff [0,1] |
| **RING** | frequency [0.0, 20000.0], mix [0,1] |
| **SSB** | frequency [-20000.0, 20000.0] |

**LFO shapes:** `sine`, `square`, `sawtooth`, `random`.

> The voice modes `echo / echo+spring / pixie / robot` are *presets built from these primitives* (e.g. echo = DELAY; spring = REVERB spring-mix; pixie/robot = HARMONY/RING), not separate effect types.

---

## Samples / WAV requirements
- Override factory samples by placing **`1.wav`, `2.wav`, `3.wav`, `4.wav`** on TINGDISK (or reference any path via `config.json` `file`).
- WAV only, mono or stereo, 8/16/24-bit or 32-bit float, up to 96 kHz.
- **Total ~1 MB** across all samples — keep them short.
- Not active until **restart** (power off via button above USB-C, push handle to start).
- (Factory file is named `1_.wav` with an underscore; your overrides use `1.wav` without.)

---

## Firmware
- **Tinktone needs firmware 1.1.2 or newer.** Firmware 1.0.9 to 1.1.1 ignore the tone files that `config.json` lists: the presets apply, but every slot plays the factory sound (horn, claps, bell, bleep). Seen on hardware 2026-12-16: 1.0.9 played only factory sounds, 1.1.2 played all eight tones. TE's 1.1.2 notes: "fix regressions since 1.0.9 parsing user json file".
- Version: macOS shows it as the USB product name, for example `EP-2350 1.1.2` (`ioreg`, key `kUSBProductString`); in update mode it is `EP-2350 Boot`. The setup guide reads it in the Load the Tones step and warns below 1.1.2.
- Files: `ep-2350_fx_mic_firmware_X_X_X.uf2` for a mic whose disk is FX MIC DISK, `ep-2350_ting_firmware_X_X_X.uf2` for TINGDISK. Latest: **1.1.2** (2026-09-07) · 1.0.8 (2025-12-05) · 1.0.7 (JSON parsing/regression fixes) · 1.0.5.
- Update mode: remove lower lid, attach USB-C, **hold the handle and double-click the small button above the USB port**. A single click turns the mic off. A disk **`FX MIC BOOT`** (or **`TING BOOT`**) appears (contains `INDEX.HTM`, `INFO_UF2.TXT`). Drag the `.uf2` there, not onto the mic disk, which is too small; **don't release the handle until it restarts**.
- Download: https://teenage.engineering/downloads/ep-2350

---

## Sample playback for the tones

The tone files are in `ting-config/samples/`: 1261, 1934, 2607 and 3279 Hz, 0.5 s each. The presets play them 3 semitones higher for mode A (slots 1–4: 1500, 2300, 3100, 3900 Hz) and 13.5 semitones higher for mode B (slots 5–8: 2751, 4218, 5685, 7153 Hz).

> [!warning] Sample playback is modulated by the handle
> With only `samples` defined (no `presets`), the factory preset changes the sample pitch with the handle position. Holding the handle to talk pitched the tones down and smeared them (1500 Hz → about 539 Hz, about 45 % purity), so they fell into the speech band, failed detection and leaked into the dictation. The fix is an explicit preset that plays samples at fixed pitch with no modulation:
> ```json
> "presets": [
>   { "pos": 0, "list": [ { "effect": "SAMPLE", "speed": 1.0, "pitch": 0.0, "level": 1.0 } ], "trigger": { "row": 0 } }
> ]
> ```
> No `handle`, `shake` or `lfo` keys means no modulation. Tones then play clean (1500 Hz, 100 % purity) at any handle position. `ting-config/config.json` ships this preset at pitch 3 for mode A and at pitch 13.5 for mode B, alternating over the four mode LEDs. Playback also needs the device awake: with the handle fully released it is silent.

---

## Sources
- **On-device `readme.pdf`** (TINGDISK) — authoritative for config schema, effect ranges, controls, recovery.
- [EP-2350 ting guide](https://teenage.engineering/guides/ep-2350) · [downloads/firmware](https://teenage.engineering/downloads/ep-2350) · [sound packs](https://teenage.engineering/downloads/ep-2350/sound-packs)
- [OP Forums: config.json discussion](https://op-forums.com/t/ep-2350-ting-customizable-samples-and-effects-via-config-json/30479)
- [Unofficial Ting Preset Editor](https://labs-te-ting-preset.vercel.app/)
