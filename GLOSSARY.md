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
