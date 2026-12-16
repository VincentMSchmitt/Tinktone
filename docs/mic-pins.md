# The mic's pins

What each pin of the mic's RP2350 does, in the terms of the
[glossary](../GLOSSARY.md). Board names are CircuitPython's (`board.…`), and
the source is Adafruit's
[EP-2350 pinout](https://learn.adafruit.com/hacking-the-teenage-engineering-ep-2350-ting/pinout).
The buttons and both handle switches close to ground: read them with a
pull-up.

| Pin | Board name | Term | What it reports or does |
| --- | --- | --- | --- |
| GP21 | `BUTTON_TOP` | Mode button | False while pressed |
| GP3 | `BUTTON_MIDDLE` | Slot button | False while pressed |
| GP1 | `BUTTON_BOTTOM` | Execute button | False while pressed |
| GP20 | `HANDLE_OUT` | Held | True while the handle is held, False when released |
| GP19 | `HANDLE_IN` | Fully squeezed | False while the handle is fully squeezed, says Adafruit. On our mic it read False both released and fully squeezed |
| GP28 | `HANDLE_POSITION`, `A2` | Handle position | Analog, lower the further it is squeezed: about 32370 released and 29850 fully squeezed by the board file. On our mic about 31840 released (31750 to 31930) and 29210 fully squeezed. The firmware learns where it rests |
| GP29 | `VOLUME`, `A3` | Knob | Analog: 0–3.3 V over its turn, higher clockwise |
| GP16, GP24, GP18, GP17 | `LED_RED1`–`LED_RED4` | Mode LEDs | On when high, top to bottom |
| GP0, GP6, GP4, GP5 | `LED_WHITE1`–`LED_WHITE4` | Slot LEDs | On when high, top to bottom |
| GP2 | `POWER_HOLD` | | Keeps the mic on while high; low switches it off. CircuitPython sets it high at start |
| GP14, GP15 | `SDA`, `SCL` | | I2C to the codec (0x1B) and the accelerometer (0x18) |
| GP8, GP9 | `I2S_DIN`, `I2S_DOUT` | | I2S: the voice from the codec, the line-out to it |
| GP10, GP11, GP12 | `I2S_WS`, `I2S_BIT_CLOCK`, `I2S_MCLK` | | I2S clocks |
| GP7, GP13, GP22, GP23, GP25 | | | Unidentified |
| GP26, GP27 | `A0`, `A1` | | Not connected |
