# Tinktone firmware

CircuitPython 11 firmware for the mic ([ADR 8](../docs/adr/0008-send-the-mic-controls-as-data-from-our-own-firmware.md)).
It sends every press, the handle and the knob as data above the voice on the line-out;
[the mic's data protocol](../docs/mic-data-protocol.md) describes the signal.

Tinktone works only with this firmware on the mic.

Unused for its sleep time, the mic says that it goes to sleep and switches itself off, so the
batteries last. Fully squeezing the handle switches it on again. It stays on while a computer is
connected over USB; a plain USB charger counts as batteries. The sleep time is 5 minutes unless
you set another in Tinktone's Settings → Hardware, with the mic's USB cable plugged in; the mic keeps
it through a power-off ([the mic's settings port](../docs/mic-settings.md)).

The mic plays an animation on its LEDs when it switches off and when it switches on. Settings →
Hardware offers twelve, or none, for each.

The firmware version is in `protocol.py` (`FIRMWARE_VERSION`), in semantic versioning: raise it
with every change to the firmware and name it in the CHANGELOG. `PROTOCOL_VERSION` rises only
when the messages or the settings requests change.

| File | What it does |
|---|---|
| `boot.py` | Runs at power-on: names the mic disk TINKTONE and the USB ports, opens the settings port, and turns off USB MIDI and HID. |
| `code.py` | Runs on the mic: audio, pins, LEDs and the settings port. |
| `animations.py` | The LED animations, without the hardware. |
| `mic.py` | Mode, slot, LEDs, voice level, when to sleep and which message goes next, without the hardware. |
| `settings.py` | The settings requests and how the settings are saved, without the hardware. |
| `protocol.py` | The message and frame format, and the versions. |
| `lib/` | Adafruit's NAU88L21 1.0.1 and Register 1.13.0 libraries, which `code.py` needs, with their MIT licences. |
| `circuitpython/` | CircuitPython 11.0.0 for the EP-2350, from circuitpython.org, with its MIT licence. `make build` puts it into `Tinktone.uf2` with the firmware. |
| `tests/` | `make test-firmware` runs them with the Mac's Python 3. `data_fixture.py` writes the recording Tinktone's decoder tests replay, `animation_fixture.py` the brightness of every LED animation, which Tinktone's tests compare with its own. |

## Put it on the mic

`make build` writes `Tinktone.uf2` into the app, at `Tinktone.app/Contents/Resources/Tinktone.uf2`.
It holds CircuitPython 11.0.0 and a mic disk named TINKTONE with the files above, so one flash
sets up the mic. Flashing replaces the mic disk and the files on it.

1. Download Teenage Engineering's firmware 1.1.2 from
   <https://teenage.engineering/downloads/ep-2350>, unzip it and keep the `.uf2` file: it
   restores the mic.
2. Remove the lower lid and connect the mic to the Mac over USB-C. With Teenage Engineering's
   firmware its mic disk is FX MIC DISK or TINGDISK, and Settings → Hardware says the mic runs
   Teenage Engineering's firmware. A mic you flashed with CircuitPython yourself shows
   CIRCUITPY, which Settings → Hardware leaves alone: drag `Tinktone.uf2` onto the boot drive by hand.
3. Click **Install Tinktone Firmware…** in Settings → Hardware. From then on, Tinktone waits for the
   mic's boot drive. On first launch, the setup guide's button test offers the same button
   while the mic disk is FX MIC DISK or TINGDISK, and goes on with the test once the mic is
   back.
4. Fully squeeze the handle and double-click the small button above the USB port. A drive named
   FX MIC BOOT or TING BOOT appears, and Tinktone copies `Tinktone.uf2` onto it. Keep the handle
   fully squeezed until the mic restarts. The mic comes back as TINKTONE, and Settings → Hardware
   shows the firmware version. If no mic disk is back 20 seconds after the boot drive went,
   Settings → Hardware says so; repeat step 4.

Tinktone copies only onto a boot drive that appears after the click, and only one whose
`INFO_UF2.TXT` names `Model: EP-2350`. By hand: drag `Tinktone.uf2` onto the boot drive in
step 4.

## Update it

With the mic's USB cable plugged in, Settings → Hardware shows **Update to** the firmware version
Tinktone carries when the mic's is older. Click it:

1. The first time, macOS asks whether Tinktone may access files on a removable volume. Allow it.
2. Tinktone reads the firmware's files on the mic disk and copies the files that changed. The
   mic restarts the code, and Settings → Hardware shows the new version.
3. When `boot.py` changed, the mic plays its animation for switching off and switches off. Fully squeeze the handle to switch it on with the new
   firmware.

If the copy fails or the new firmware doesn't start, Tinktone puts the old files it read back
and says why. It writes back only the files that changed. If it can't write one back, it still
puts back the others and names that file. Nothing is saved on the Mac: to put the whole firmware
back, flash it again (below).

Before it copies anything, Tinktone checks that the files fit on the mic disk. If they don't,
it changes nothing and says how much space is missing; make room on TINKTONE and try again.

To put the whole Tinktone firmware back, for example when the mic no longer answers, click
**Restore** in Settings → Hardware, then **Tinktone firmware** with the version Tinktone carries, and
do step 4 of "Put it on the mic". Flashing replaces the mic disk and the files on it.

Copying the changed files to TINKTONE by hand with `cp -X` still works: the mic restarts the
code on its own, and a changed `boot.py` takes effect only at the next power-on.

The serial console, the USB port named Tinktone Console (`screen /dev/cu.usbmodem1101`, the
number depends on the USB socket), prints the firmware version, the protocol version, the sleep
time and how long after power-on the mic was ready, and `overflow` when the audio can't keep
up.

## Restore the stock firmware

In Settings → Hardware, click **Restore**, then **Stock firmware from a file…**, and pick Teenage
Engineering's `.uf2`. Tinktone names it, for example "Teenage Engineering's firmware 1.1.2 for
the FX MIC", and refuses any other file. Then do step 4 above: Tinktone copies the file onto
the boot drive, and the mic comes back as FX MIC DISK or TINGDISK. If the file is for the other
mic than the boot drive's, Tinktone asks first.

Tried once on 2026-12-18 with firmware 1.1.2: the mic took Teenage Engineering's firmware, and
Install Tinktone Firmware… put the Tinktone firmware back. Tinktone doesn't work with the stock
firmware.
