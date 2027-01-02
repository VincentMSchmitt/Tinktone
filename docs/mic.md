# The mic

Hardware reference for the Teenage Engineering EP-2350 as Tinktone uses it: a voice and button
input device for AI coding agents. Teenage Engineering sells it as "FX MIC" and sold it earlier as
"Ting", the same hardware in another colour and under another name.
Tinktone needs its own firmware on the mic
([ADR 8](adr/0008-send-the-mic-controls-as-data-from-our-own-firmware.md)):
[firmware/README.md](../firmware/README.md) says how to put it on,
[The mic's data protocol](mic-data-protocol.md) what it sends, and [The mic's pins](mic-pins.md)
what each pin of its chip does.
Authoritative source for the stock firmware: the on-device `readme.pdf` (TINGDISK), cross-checked
with TE web docs.

---

## TL;DR

1. **The mic is NOT a USB audio interface.** Its USB-C port only does **power + file management** (mounts as a disk: FX MIC DISK or TINGDISK with the stock firmware, TINKTONE with the Tinktone firmware), and with the Tinktone firmware a [settings port](mic-settings.md). Audio does **not** travel over USB.
2. **Audio reaches the Mac via the analog line-out → Ugreen USB adapter.** A C-Media adapter shows up in macOS as **`USB Audio Device`** (1 input channel, 48 kHz).
3. **With the stock firmware the buttons send NO data to the computer**: no HID, MIDI, keyboard or any other data channel. The **Tinktone firmware sends every press, the handle and the knob as data** above the voice on the line-out, at 9–16.5 kHz, and plays a pilot from 18 to 19.5 kHz whose pitch says how far the handle is squeezed.
4. **With the stock firmware the mic is only live while the handle is pushed.** Pushing the handle powers on AND enables the microphone. Releasing → (battery) power-save after 5 min, off after 20 min; on USB it stays powered. The Tinktone firmware switches the mic off after its sleep time unused (5 min unless set in Settings → Hardware), unless a computer is connected over USB.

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

With the stock firmware:

- **Handle (squeeze)** — push to power on **and to enable the mic**. Handle **position (0–100%) modulates an effect parameter** (which one is preset-defined). Continuous control, not a clean digital button.
- **Mode button (orange)** — selects voice/effect preset position: **`[ clean, echo, echo+spring, pixie, robot ]`** (clean + 4 effect presets). **4 mode LEDs** show the position; position 0 (clean) = **no mode LED lit**.
- **Slot button (green)** — selects sample slot: factory **`[ siren, alarm, gunshot, monkey boy ]`** (4 slots; replaceable). **4 slot LEDs** show the selection.
- **Execute button (white)** — plays the selected sample.
- **Shake (accelerometer)** — temporarily modifies the effect; behavior is preset-dependent.

With the Tinktone firmware:

- **Handle** — held or released, and how far it is squeezed, all sent as data. Fully squeezing it switches the mic on. Wait until the LEDs light up before you speak: the mic is still starting until then, and what you say is lost. Tried once on 2027-01-02, counting quickly from the squeeze on: Tinktone typed everything from "three".
- **Sleep** — unused for its sleep time, 5 minutes unless set in Settings → Hardware (no press, the knob not turned, the handle released), the mic says that it goes to sleep and switches itself off. It stays on while a computer is connected over USB; a plain USB charger counts as batteries.
- **Mode button** — cycles mode off (no mode LED) and modes 1–4; the mode LEDs fill up from the top.
- **Slot button** — cycles slots 1–4; the slot LEDs fill up from the top.
- **Execute button** — Tinktone sends the action of the slot it is pressed in. In mode off it sends nothing.
- **Knob** — sets the voice level only; the data keeps its level.
- Mode, Slot and Execute work whether the handle is held or released.
- **Shake (accelerometer)** — not read yet.

---

## Connectivity model (important)

```
                 ┌─────────────────────────────┐
   USB-C ───────▶│ Power (5V/1A) + TINGDISK     │   files only — NO audio
                 │ mass storage when powered on │
   EP-2350       └─────────────────────────────┘
        │
        │ stereo line-out (analog, 2 VRMS): voice, and with the Tinktone firmware its data
        ▼
   ┌──────────────────┐   USB    ┌──────────────┐
   │ Ugreen USB audio │ ───────▶ │ macOS input  │  "USB Audio Device" (C-Media)
   │ adapter (C-Media)│          │ CoreAudio    │   1 in ch, 48 kHz
   └──────────────────┘          └──────────────┘
```

- **Capture:** Tinktone reads the `USB Audio Device` input (the Ugreen) at 48 kHz, so the data above the voice arrives.
- Both cables can be connected at once (USB-C for power/files, line-out→Ugreen for audio).

### Verified (2026-06-27)
- `/Volumes/TINGDISK` mounts when powered on. Default contents: `1_.wav` (factory sample), `readme.pdf`, `System Volume Information/`. **No `config.json` by default — you create it.**
- Factory `1_.wav`: PCM s16le, **16 kHz, stereo, 16-bit, 6.41 s, 410 KB**.

---

## Update mode

Tinktone's Settings → Hardware flashes the mic this way: Install Tinktone Firmware… for the Tinktone
firmware, and Restore → Stock firmware from a file… for Teenage Engineering's
([firmware/README.md](../firmware/README.md)). Both were tried on 2026-12-18.

- Update mode: remove lower lid, attach USB-C, **fully squeeze the handle and double-click the small button above the USB port**. A single click turns the mic off. A disk **`FX MIC BOOT`** (or **`TING BOOT`**) appears (contains `INDEX.HTM`, `INFO_UF2.TXT`, which names `Model: EP-2350`). Drag the `.uf2` there, not onto the mic disk, which is too small; **don't release the handle until it restarts**.
- Stock firmware downloads: https://teenage.engineering/downloads/ep-2350

---

## Sources
- **On-device `readme.pdf`** (TINGDISK) — authoritative for config schema, effect ranges, controls, recovery.
- [EP-2350 guide](https://teenage.engineering/guides/ep-2350) · [downloads/firmware](https://teenage.engineering/downloads/ep-2350) · [sound packs](https://teenage.engineering/downloads/ep-2350/sound-packs)
- [OP Forums: config.json discussion](https://op-forums.com/t/ep-2350-ting-customizable-samples-and-effects-via-config-json/30479)
- [Unofficial Ting Preset Editor](https://labs-te-ting-preset.vercel.app/)
