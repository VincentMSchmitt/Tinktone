# First use

This tutorial takes you from a freshly installed Tinktone to your first
dictation and your first button press. You need the Ting mic connected
through a USB audio adapter, and Tinktone installed as the
[README](../README.md#install) describes.

1. Open Settings from the menu bar microphone and select General.
   Grant Microphone and
   Accessibility. Apple Speech also needs Speech Recognition permission.
2. Select your USB line input. Input volume adjusts the selected device’s
   macOS gain for all apps. The slider is disabled for fixed-gain and offline
   devices. Squeeze the handle and check the 15-segment input level meter.
   The app captures 16 kHz mono PCM in 50 ms blocks. It infers the end of
   speech from silence. It cannot read the handle directly over USB.
3. If the mic already has the project tones, skip loading them again.
   Otherwise connect TINGDISK and select Load tones. The app backs up
   existing files under ~/.tinktone/backup-… before replacing them.
   Eject and restart the mic. Click Test button and play one tone to
   verify detection without sending that action.
4. Choose an engine in Settings. If MacWhisper was selected but missing,
   Apple Speech is used with the system language. It requires on-device
   recognition support and never falls back to server recognition.
   For whisper.cpp select a downloaded model file. External Whisper
   programs remain separate installs. To change a custom command, quit
   before editing stt_command and stt_output in config.json, then reopen.
5. For a first test, dictate into TextEdit. The Typing section lists apps
   that cannot receive dictation. Add apps with + and remove them with −.
   Tinktone is always excluded. Switching apps during transcription drops
   the result. Button macros labeled Text + Enter submit their text immediately.
6. Close the setup window to keep listening in the menu bar. Use Pause
   Listening to stop capture. Transcript logging is optional and saves
   plain text under ~/Library/Logs/Tinktone-activity.log by default.
