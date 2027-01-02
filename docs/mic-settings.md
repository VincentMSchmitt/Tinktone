# The mic's settings port

Reference for the serial port over USB on which Tinktone reads and changes the mic's settings
([ADR 8](adr/0008-send-the-mic-controls-as-data-from-our-own-firmware.md)). The Tinktone firmware
opens it in `firmware/boot.py` and answers on it in `firmware/settings.py`; Tinktone talks to it
in `Sources/Tinktone/MicSettings.swift`. Settings → Hardware shows what it says.

## Finding the port

With the mic's USB cable plugged in, the firmware shows two serial ports next to the mic disk:

| USB name | What it is |
|---|---|
| Tinktone Console | CircuitPython's serial console: the firmware's start line, [`overflow`](#overflow-on-the-console), and the REPL |
| Tinktone Settings | The settings port |

macOS names the port files after the USB socket, such as `/dev/cu.usbmodem1101` for the console
and `/dev/cu.usbmodem1103` for the settings port, so Tinktone finds the settings port by the name
of its USB interface, `Tinktone Settings`, and checks that the answer to `hello` comes from the
Tinktone firmware. Tinktone keeps the port to itself while it is open.

The ports and the names exist only with `boot.py` on the mic, and only after the power-on that
follows copying it there.

## Requests

A request is one line of text ending in a newline; the mic answers each with one line, `ok …` or
`error …`. A carriage return before the newline is ignored, and so are empty lines. You can try
it by hand while Tinktone is quit: `screen /dev/cu.usbmodem1103`.

| Request | Answer |
|---|---|
| `hello` | `ok tinktone 0.3.0 protocol=4`: the firmware version and the protocol version |
| `get` | `ok sleep_after_s=300`: the sleep time in seconds |
| `set sleep_after_s 600` | `ok sleep_after_s=600`, once the value is saved |
| `get switch_off_animation` | `ok switch_off_animation=band`: the LED animation for switching off |
| `get switch_on_animation` | `ok switch_on_animation=bloom`: the LED animation for switching on |
| `set switch_off_animation comet` | `ok switch_off_animation=comet`, once the value is saved; the same for `switch_on_animation` |
| `pause` | `ok paused`: CircuitPython doesn't restart the code when files change on the mic disk, for a minute or until `reload` |
| `reload` | `ok reloading`, then the mic restarts its code; ask `hello` until it answers |
| `switch off` | `ok switching off`, then the mic says it goes to sleep, plays its animation for switching off, and resets, which switches it off |

The sleep time is how long the mic stays on unused on batteries before it switches off. It is a
whole number of seconds from 60 to 3600, 300 unless set. A new sleep time applies at once.

## LED animations

The mic plays one animation when it switches off and one when it switches on, `band` and `bloom`
unless set:

| Name | Seconds | What the LEDs do |
|---|---|---|
| `none` | 0 | Nothing |
| `band` | 2.0 | A soft light runs from top to bottom |
| `comet` | 1.4 | A bright head runs down with a fading tail |
| `there_and_back` | 2.4 | The soft light runs down and comes back up |
| `two_bands` | 1.4 | The mode LEDs and the slot LEDs each run their own light |
| `bloom` | 1.6 | Opens from the middle to both ends, then fades |
| `old_tv` | 1.0 | All light up, then collapse into the middle |
| `breath` | 2.6 | All swell slowly and fade |
| `heartbeat` | 1.3 | Two beats, the second softer |
| `fill_and_drain` | 2.0 | Fills from the top, then empties from the top |
| `drops` | 3.4 | Lights fall one by one, stack up, then fade |
| `sparkle` | 2.2 | Single lights twinkle |
| `handover` | 1.8 | The mode LEDs glow, then the slot LEDs |

- **Switching off:** when the mic goes to sleep, after it told Tinktone so, and on `switch off`.
  Pressing a button or squeezing the handle while it plays keeps the mic on, except on
  `switch off`.
- **Switching on:** only after the power came on, not after `reload`. The mic works while it
  plays. A press, or squeezing the handle again, ends it, and the LEDs show the mode and the slot.

`firmware/animations.py` computes them on the mic and `Sources/Tinktone/MicAnimation.swift` in
Settings → Hardware. After changing one, change the other and run
`python3 firmware/tests/animation_fixture.py`: the tests of both compare them with that fixture.

Errors:

| Answer | Why |
|---|---|
| `error unknown` | not one of the requests above |
| `error not a number` | the value isn't a whole number |
| `error out of range` | the value is outside 60–3600 |
| `error not an animation` | the value isn't one of the [animations](#led-animations) |
| `error too long` | the line is longer than 64 bytes |
| `error not text` | the line has bytes that aren't printable ASCII |

## Firmware updates

Settings → Hardware updates the firmware ([firmware/README.md](../firmware/README.md#update-it)).
First Tinktone checks that the changed files fit on the mic disk, counted in whole clusters and
with room for the 4 KB `._` file macOS writes next to each file; if they don't, it sends nothing.
Then it sends `pause` and waits up to 3 seconds for `ok paused`, copies the changed files onto
the mic disk, then sends `reload` and asks `hello` once a second until the mic answers with the
new firmware version. When `boot.py` changed, Tinktone ejects the mic disk and sends
`switch off` instead of `reload`: the new `boot.py` runs at the next power-on. A mic before
protocol 3 knows none of these requests; Tinktone copies the files without pausing, and the mic
restarts its code by itself.

## Saving

Saving erases a flash sector and stalls the mic for about 40 ms. So the mic saves only a changed
value, and only while the handle is released, when the voice and the pilot are muted, and once its
last message has been over for 200 ms: until then the mic still holds the end of the message, and
the stall would damage it. It answers a `set` only once the value is saved: while the handle is held, the answer
waits until it is released. A set back to the saved value before saving is answered at once.

A save can't be heard on the line-out: in a recording of ten saves on 2027-01-01 there was no
click, only the line's own noise about 1 dB quieter for those 40 ms. Firmware before 0.2.2 didn't
wait the 200 ms, and a save right after the mic's last message damaged that message.

The stall can make the microphone input lose step with its clock. It then gives loud noise instead
of the voice until it is started again. So the mic starts it again each time the handle is held,
and after an `overflow`. Firmware before 0.2.3 didn't, and needed a restart.

The settings are one record at the start of the chip's non-volatile memory (4 KB):

| Bytes | Content |
|---|---|
| 0–1 | `TT` |
| 2 | layout, now 2 |
| 3–4 | sleep time in seconds, high byte first |
| 5 | animation for switching off, by its place in the table of [animations](#led-animations), from 0 |
| 6 | animation for switching on, the same way |
| 7–8 | CRC-16/CCITT-FALSE of bytes 0–6, high byte first |

A blank, damaged or unknown record means the defaults. A new layout gets a new layout number. Layout 1,
before firmware 0.3.0, had no animations and its CRC in bytes 5–6; the mic still reads its sleep
time.

## Overflow on the console

The mic prints `overflow` when it fell more than 40 ms behind with the sound from its microphone
and CircuitPython dropped what had piled up. Writing to the mic's flash does that, because
CircuitPython stops the audio while it erases and writes a sector:

- **Files written to the mic disk**, as in a firmware update. Each write or delete brings a few
  lines, up to about two seconds after it.
- **A saved setting.** The mic saves only while the voice is muted (see [Saving](#saving)).

Dictation doesn't bring it: on 2027-01-01 the console stayed free of `overflow` for 27 minutes
with several dictations. A write to the mic disk while the handle is held can cut a short gap into
the voice, so don't dictate while files are being copied onto the mic disk.

## Versions

[The mic's data protocol](mic-data-protocol.md#versions) explains the firmware version and the
protocol version. A mic whose protocol version is below 2 has no settings port: Settings → Hardware
then asks for a firmware update instead of the USB cable. `pause`, `reload` and `switch off`
came with protocol 3, the LED animations with protocol 4.
