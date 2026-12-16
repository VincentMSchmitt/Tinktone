# Tinktone

Driving an AI coding agent from a handheld mic: speech becomes typed text,
button presses become keystrokes.

## Language

**Mic**:
The Teenage Engineering EP-2350 "Ting" handheld microphone that Tinktone
listens to.
_Avoid_: Tink, FX MIC, device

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

**Tone**:
A short pure sine played by the mic from one of its sample slots, which
Tinktone hears as a button press.
_Avoid_: cue, beep, sample

**Mode button**:
The mic's orange button; in Tinktone it switches between mode A and mode B.
_Avoid_: orange button, preset button

**Slot button**:
The mic's green button; it selects the next of the four slots in the
current mode.
_Avoid_: green button, selector

**Execute button**:
The mic's white button; it plays the selected slot's tone.
_Avoid_: white button, trigger

**Mode LEDs**:
The mic's four red LEDs. They fill up from the top to show the mode; none
is lit for mode off.
_Avoid_: red LEDs, preset LEDs

**Slot LEDs**:
The mic's four white LEDs. They fill up from the top to show the slot.
_Avoid_: white LEDs

**Knob**:
The round trim pot under the mic's lower lid. With the Tinktone firmware it
sets the voice level only.
_Avoid_: volume, trim pot, pot

**Slot**:
One of the eight numbered places a tone maps to, each with one action.
Slots 1–4 belong to mode A, slots 5–8 to mode B. The app shows a slot
by its mode and its place in that mode, such as Mode B · Slot 1.
_Avoid_: button, cue slot

**Mode**:
The group of four slots that the mode button selects: the 1st or 3rd mode
LED is mode A, the 2nd or 4th is mode B, which plays the tones higher.
_Avoid_: bank, page, preset

**Mode off**:
The mic with no mode LED lit. It plays its tones lower than mode A, and
Tinktone sends nothing for them; dictation works as usual.
_Avoid_: mute, disabled mode, buttons off

**Action**:
What Tinktone does when a slot's tone is heard: a keystroke, a key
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
The disk the mic shows on the Mac over USB-C, where its `config.json` and
tone files live. It can appear as FX MIC DISK or TINGDISK.
_Avoid_: mic storage, USB drive

**Stock firmware**:
The firmware Teenage Engineering ships on the mic. It plays tones, which
Tinktone hears as button presses.
_Avoid_: factory firmware, original firmware

**Tinktone firmware**:
Tinktone's own firmware for the mic, in `firmware/`. It replaces the stock
firmware and sends the mic's controls as data above the voice.
_Avoid_: custom firmware, our firmware

**Pilot**:
The high tone the mic plays with the Tinktone firmware while the handle is
held.
_Avoid_: carrier, handle tone

**Message**:
What the Tinktone firmware sends as data: an event, such as a press, and the
mic's whole state at that moment.
_Avoid_: packet, frame (a frame is how one message is coded on the line)
