# 8. Send the mic's controls as data from our own firmware

## Status

Accepted (2026-12-16). Supersedes [ADR 1](0001-detect-mic-buttons-as-audio-tones.md) and
[ADR 7](0007-turn-the-buttons-off-with-no-mode-led.md). Its data link is superseded by
[ADR-0010](0010-send-faster-with-sixteen-pitches-and-a-pitched-pilot.md) (2026-12-17). Its USB
setup was worked out on 2026-12-17: the settings port, the names on USB and the two versions.

## Context

[ADR 1](0001-detect-mic-buttons-as-audio-tones.md) gets the buttons to the Mac as tones that the
stock firmware plays into the line-out. That leaves gaps: Tinktone hears only Execute, never a
press of Mode or Slot; it guesses the handle from the sound, so dictation ends on a pause and
the handle in Settings flickers; the tones sit in the speech band; and they depend on the
firmware's pitch shift, which loses the highest mode B tone. The mic offers far more than three
buttons: two handle switches and a position sensor, a volume knob, 8 LEDs, an accelerometer.

The mic is an RP2350 with a NAU88L21 codec. CircuitPython 11 supports it, and its USB boot
loader sits in the chip's ROM, so no firmware can break it: Teenage Engineering's firmware can
always be flashed back. In use, only the 3.5 mm cable should be needed; it carries one way.

Spikes on the branch `spike/high-band-data` measured the path through the user's USB adapter:

- It passes 15–19.5 kHz, above the voice.
- A two-pitch data link at 1000 bits/s lost 2.6 % of its frames to interference bursts under a
  millisecond, whose source (codec or adapter) is open.
- At 500 bits/s with Hamming(7,4) and interleaving, 2 of 1,197 frames were lost, none of 240
  while the user talked loudly.

A spike on the branch `spike/mic-settings` showed that the chip's non-volatile memory (4 KB)
keeps a value through a power-off, that a second serial port works next to the console while
the Mac can still write to the mic disk, and that saving stalls the mic for about 40 ms, which
made its audio input lose samples on 3 of 4 saves. macOS names a port's file after the USB
socket, not after anything the firmware can set.

## Decision

We will write our own firmware for the mic in CircuitPython, kept in `firmware/` in this
repository. It replaces the stock voice effects and sound playback; it offers everything the
hardware can do, and Tinktone chooses what to use.

- The mic keeps its mode, one of 4, and slot, and shows them on its LEDs as
  the stock firmware does, plus an animation when it switches off and one when it switches on. Users
  pick each from a list in Settings → Hardware, or none; they don't design their own.
- It sends one way over the line-out, above the voice: a pilot tone while the handle is held, and
  frames at 500 bits/s with Hamming(7,4), interleaving, a sync word and a CRC-16. They carry
  every press, Execute with its mode and slot (sent twice), the handle position, the knob, and
  its full state repeated while anything changes, so a lost frame is made good by the next one.
  It reports going to sleep and waking up, with its protocol version.
- The voice is low-passed below the data band. The knob sets the voice level only.
- Tinktone finds the data band for each adapter by calibration: over USB it has the mic play a
  sweep and measures what arrives. Until then the mic uses 15–19.5 kHz.
- USB is for setup only: a settings port, a second serial port next to the console, for
  requests and settings, which the mic keeps in its own memory, and the mic disk for firmware
  files. Tinktone installs and updates the firmware, and flashes the stock firmware back from a
  file the user downloads.
  - The app carries the firmware, with the Adafruit libraries it needs (MIT) in `firmware/lib/`.
    Settings → Hardware offers an update when the mic's firmware version is older than the app's.
  - An update starts only if the changed files fit on the mic disk: a copy that runs out of space
    can leave files that are neither the old nor the new ones. It reads the firmware's files on
    the mic disk, then copies only the files that differ, `code.py` last, writing
    their bytes only and waiting until the disk has them. A mic from protocol 3 on pauses
    CircuitPython's reload on `pause` and restarts the code on `reload`, so it never starts
    half-copied code; the pause ends by itself after a minute. An older mic restarts the code by
    itself once the files are there.
  - A new `boot.py` runs only at power-on: Tinktone ejects the mic disk and sends `switch off`.
    The mic plays its animation for switching off and resets, which switches it off, and fully squeezing the handle starts the new
    firmware.
  - If the copy fails, or the new firmware doesn't answer within 20 seconds, the files that
    changed go back, each one even when another can't. Nothing is saved on the Mac: to put the
    whole firmware back, Settings → Hardware → Restore flashes it again.
  - For the first install, the build writes one `.uf2`, `Tinktone.uf2` in the app: CircuitPython
    11.0.0 for the EP-2350, kept in `firmware/circuitpython/` with its MIT licence, and a 1 MB
    FAT12 mic disk named TINKTONE with the firmware, written byte by byte, at flash 0x10100000,
    where CircuitPython 11 keeps the mic disk on this board. CircuitPython keeps a disk it finds,
    so one flash through the boot drive sets up the mic. A mic on CircuitPython alone, with its
    mic disk CIRCUITPY, comes only from flashing it by hand, and Tinktone leaves it to the user.
  - Settings → Hardware flashes the `.uf2`: with a mic disk named FX MIC DISK or TINGDISK it offers
    Install Tinktone Firmware…, and Restore offers the Tinktone firmware again and the stock
    firmware from a file the user downloaded, recognised by the text in its blocks. The click is the go-ahead: Tinktone
    listens for the boot drive, FX MIC BOOT or TING BOOT with `Model: EP-2350` in its
    `INFO_UF2.TXT`, only from then on, and copies the file onto it by itself. A mic disk that
    isn't back 20 seconds after the boot drive went is reported.
  - The firmware names everything on USB: the mic disk TINKTONE, the ports Tinktone Console and
    Tinktone Settings, and the device EP-2350 FX MIC by Teenage Engineering. Tinktone finds the
    settings port by its name and checks the answer to `hello`.
  - A request is one line of text, answered with one line, `ok …` or `error …`, so the port can
    be tried by hand in a terminal. The mic refuses lines over 64 bytes and bytes that aren't
    text, and nothing it receives stops it.
  - The mic keeps its settings in the chip's non-volatile memory as one record: a marker, a
    layout version, the values and a CRC-16. A blank, damaged or unknown record means the
    defaults. It saves only a changed value, only while the handle is released and its last
    message is out, and confirms a change only once it is saved.
  - Two versions: the firmware version, in semantic versioning, says which firmware it is and
    goes only over USB. The protocol version, a counter, says which messages and requests the
    firmware understands, rises only when they change, and goes with sleep and wake and over
    USB.
- Tinktone supports only this firmware. It stops detecting tones (ADR 1) and loading them onto
  the mic (ADR 7); a mic with the stock firmware has to be flashed first.

## Consequences

- Dictation can follow the handle exactly, and Settings can show the mic's mode, slot and
  handle as they change.
- Up to 16 actions; the highest mode B tone stops being a special case.
- A mode is always selected, so at least one mode LED is lit while the mic is on. To send no
  shortcuts, people pause listening in Tinktone, which stops dictation too.
- The protocol has room for the accelerometer and the battery level later.
- The mic has to be flashed once, with the handle fully squeezed and a button pressed.
- Each firmware release ties the first install to one CircuitPython version, and a new
  CircuitPython means checking where it keeps the mic disk.
- Later firmware updates take one click in Settings → Hardware. Writing to the mic disk needs macOS's
  permission for removable volumes, asked once, and again after every ad-hoc signed build.
- The app carries copies of Adafruit's libraries, which are updated by hand.
- Tinktone reads the mic one way only, but has a firmware to maintain. The tone detector, Load
  Tones and the tone steps of the setup guide go.
- Tinktone no longer works with a mic on the stock firmware.
- The line-out loses the voice above about 7 kHz and carries a faint high tone some people hear.
- Only one adapter was measured. One that cuts the high band leaves no room for data, which is
  why calibration decides the band.
- CircuitPython kept up at 48 kHz once frame buffers were made at startup, but it is slow; the
  firmware may have to move to C.
- The mic's settings change only while its USB cable is plugged in, which forms a ground loop
  with some audio adapters. Tinktone shows what the mic said last.
- A change to `boot.py`, which names the mic and opens the settings port, takes effect only at
  the next power-on: a reset from software switches this mic off.
- Tools that look for a disk named CIRCUITPY, such as circup and Mu, no longer find the mic on
  their own.
