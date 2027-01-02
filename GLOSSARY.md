# Tinktone

Driving an AI coding agent from a handheld mic: speech becomes typed text,
button presses become keystrokes.

## Language

**Mic**:
The Teenage Engineering EP-2350 handheld microphone that Tinktone listens
to, sold as "FX MIC" and earlier as "Ting". Both are the same hardware.
_Avoid_: Tink, device

**Handle**:
The mic's push-to-talk grip; the mic passes voice only while it is held.
_Avoid_: trigger, PTT button

**Held**:
The handle squeezed, however little. The mic passes voice only while the
handle is held.
_Avoid_: in, handle in, fully in, pressed

**Released**:
The handle at rest, not squeezed.
_Avoid_: out, handle out, seated

**Handle position**:
How far the handle is squeezed, from released to fully squeezed.
_Avoid_: handle pressure, handle value

**Fully squeezed**:
The handle squeezed all the way in, as far as it goes. A held handle need
not be fully squeezed. Fully squeezing the handle switches the mic on.
_Avoid_: fully in, handle in, seated

**Asleep**:
The mic switched off by its firmware after going unused. Fully squeezing the
handle wakes it.
_Avoid_: standby, power-save, idle

**Sleep time**:
How long the mic stays on unused on batteries before it switches itself off:
5 minutes unless set in Settings → Hardware. Settings → Hardware says "Switch off
after".
_Avoid_: timeout, auto-off

**Mode button**:
The mic's orange button; it moves to the next mode, and after mode 4 to mode off.
_Avoid_: orange button, preset button

**Slot button**:
The mic's green button; it selects the next of the four slots in the
current mode.
_Avoid_: green button, selector

**Execute button**:
The mic's white button; Tinktone sends the action of the slot it is pressed in.
_Avoid_: white button, trigger

**Mode LEDs**:
The mic's four red LEDs. They fill up from the top to show the mode; none
is lit for mode off.
_Avoid_: red LEDs, preset LEDs

**Slot LEDs**:
The mic's four white LEDs. They fill up from the top to show the slot.
_Avoid_: white LEDs

**LED animation**:
What the mode and slot LEDs play when the mic switches off or on, such as
Band or Bloom. Picked in Settings → Hardware.
_Avoid_: sweep, light show, LED effect

**Knob**:
The round trim pot under the mic's lower lid. With the Tinktone firmware it
sets the voice level only.
_Avoid_: volume, trim pot, pot

**Slot**:
One of the four places in each mode, each with one action, so sixteen in
all. The app shows a slot by its mode and its place in that mode, such as
Mode 2, slot 1.
_Avoid_: button, cue slot

**Mode**:
The group of four slots that the mode button selects, 1 to 4. The mode
LEDs fill up from the top to the mode: one LED for mode 1, all four for
mode 4.
_Avoid_: bank, page, preset

**Mode off**:
The mic with no mode LED lit. Execute sends nothing; dictation works as
usual.
_Avoid_: mute, disabled mode, buttons off

**Action**:
What Tinktone does when Execute is pressed in a slot: a keystroke, a key
combination or a macro.
_Avoid_: command, binding

**Macro**:
An action that types a fixed text, optionally followed by Enter.
_Avoid_: snippet, text action

**Dictation**:
The text transcribed from one stretch of speech and typed into the app in
front.
_Avoid_: prompt, transcript

**Engine**:
Apple SpeechAnalyzer uses SpeechTranscriber to turn speech into dictation on this Mac.
_Avoid_: STT, model

**Excluded app**:
An app that never receives dictation or actions from Tinktone.
_Avoid_: blocked app, deny list

**Mic disk**:
The disk the mic shows on the Mac over USB-C, where its firmware's files
live. With the Tinktone firmware it is TINKTONE; with the stock firmware
it can appear as FX MIC DISK or TINGDISK.
_Avoid_: mic storage, USB drive

**Stock firmware**:
The firmware Teenage Engineering ships on the mic. Tinktone doesn't work
with it.
_Avoid_: factory firmware, original firmware

**Tinktone firmware**:
Tinktone's own firmware for the mic, in `firmware/`. It replaces the stock
firmware and sends the mic's controls as data above the voice.
_Avoid_: custom firmware, our firmware

**Settings port**:
The serial port over USB on which Tinktone reads and changes the mic's
settings, named Tinktone Settings. It exists with the Tinktone firmware,
next to the serial console, named Tinktone Console.
_Avoid_: data port, serial channel, CDC2

**Firmware version**:
Which Tinktone firmware the mic runs, in semantic versioning, such as 0.1.0.
_Avoid_: firmware build

**Protocol version**:
Which messages and settings requests the Tinktone firmware understands: a
counter that rises only when they change. A mic below 2 has no settings
port.
_Avoid_: firmware version (for this number)

**Pilot**:
The high tone the mic plays with the Tinktone firmware while the handle is
held. Its pitch says the handle position.
_Avoid_: carrier, handle tone

**Message**:
What the Tinktone firmware sends as data: an event, such as a press, and the
mic's whole state at that moment.
_Avoid_: packet, frame (a frame is how one message is coded on the line)
