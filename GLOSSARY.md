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
Slots 1–4 belong to mode A, slots 5–8 to mode B.
_Avoid_: button, cue slot

**Mode**:
The group of four slots that the mode button selects: A plays the tones as
recorded, B plays them higher.
_Avoid_: bank, page, preset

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
The speech recognizer that turns speech into dictation: Apple Speech,
MacWhisper, whisper.cpp, openai-whisper or a custom command.
_Avoid_: STT, model

**Excluded app**:
An app that never receives dictation or actions from Tinktone.
_Avoid_: blocked app, deny list

**TINGDISK**:
The disk the mic shows on the Mac over USB-C, where its `config.json` and
tone files live.
_Avoid_: mic storage, USB drive
