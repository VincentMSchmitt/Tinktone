# Tinktone firmware

CircuitPython 11 firmware for the mic ([ADR 8](../docs/adr/0008-send-the-mic-controls-as-data-from-our-own-firmware.md)).
It sends every press, the handle and the knob as data above the voice on the line-out;
[the mic's data protocol](../docs/mic-data-protocol.md) describes the signal.

Tinktone works only with this firmware on the mic.

Unused for 5 minutes, the mic says that it goes to sleep and switches itself off, so the
batteries last. Fully squeezing the handle switches it on again. It stays on while a computer is
connected over USB; a plain USB charger counts as batteries.

| File | What it does |
|---|---|
| `code.py` | Runs on the mic: audio, pins and LEDs. |
| `mic.py` | Mode, slot, LEDs, voice level, when to sleep and which message goes next, without the hardware. |
| `protocol.py` | The message and frame format. |
| `tests/` | `make test-firmware` runs them with the Mac's Python 3. `data_fixture.py` writes the recording Tinktone's decoder tests replay. |

## Put it on the mic

Flashing erases the mic disk and the files on it.

1. Download Teenage Engineering's firmware 1.1.2 from
   <https://teenage.engineering/downloads/ep-2350>, unzip it and keep the `.uf2` file: it
   restores the mic.
2. Download CircuitPython 11.0.0 for the EP-2350 from
   <https://circuitpython.org/board/teenage_engineering_ep2350/>.
3. Download `adafruit_nau88l21.py` from
   <https://github.com/adafruit/Adafruit_CircuitPython_NAU88L21> and the `adafruit_register`
   folder from <https://github.com/adafruit/Adafruit_CircuitPython_Register>.
4. Remove the lower lid and connect the mic to the Mac over USB-C.
5. Fully squeeze the handle and double-click the small button above the USB port. A drive named
   FX MIC BOOT or TING BOOT appears; its `INFO_UF2.TXT` should name an RP2350.
6. Drag the CircuitPython `.uf2` onto that drive, still holding it fully squeezed. The mic restarts as
   CIRCUITPY.
7. Copy `code.py`, `mic.py` and `protocol.py` to the root of CIRCUITPY, and
   `adafruit_nau88l21.py` and `adafruit_register/` into a folder `lib`. The mic starts the code
   on its own.

The serial console (`screen /dev/tty.usbmodem*`) prints the firmware version and how long after
power-on it was ready, and `overflow` when the audio can't keep up.

## Restore the stock firmware

Repeat steps 4–5, drag Teenage Engineering's `.uf2` onto the boot drive and wait for the
restart. This hasn't been tried with this mic yet, and Tinktone doesn't work with the stock
firmware.
