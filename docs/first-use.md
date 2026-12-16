# First use

This tutorial takes you from a freshly installed Tinktone to your first
dictation and your first button press. You need the Ting mic, a 3.5 mm
cable, a USB audio adapter, and Tinktone installed as the
[README](../README.md#install) describes.

The first time you open Tinktone, the setup guide opens. Follow its steps:

1. Connect the mic's line-out to the mic jack of the USB audio adapter, and
   the adapter to your Mac. The guide selects the adapter when it appears.
   You can pick another input.
2. Allow Microphone access.
3. Squeeze the handle and speak until the level meter shows your voice
   clearly. Adjust the input volume if needed.
4. Load the tones. Connect the mic over USB-C and wait for its disk name
   (for example, FX MIC DISK or TINGDISK). The guide shows the mic’s
   firmware. Below 1.1.2 the mic plays its own sounds instead of the
   tones, so update it first: the guide links to the download and says
   how. Click Back Up and Install.
   Tinktone backs up the files it replaces under `~/.tinktone/backup-…`.
   Eject the mic’s disk and restart the mic. If the mic already has the
   Tinktone tones, skip this step.
5. Test the buttons. Release the handle to press Mode or Slot, and squeeze
   it to press Execute. With no mode LED lit the mic is in mode off, so press
   Mode first. Press Execute, then Slot and Execute, then Mode and
   Execute. Each button lights up on the drawing when its tone is heard. No
   keys are sent during the test.
6. Choose an installed speech language. If your language is missing,
   install its speech assets in macOS and refresh the list. You can change
   the language later in Settings → Audio.
7. Allow Accessibility, so Tinktone can type and send keys.
8. Try it: squeeze the handle, speak and let go. The dictation appears in
   the guide.
9. Choose whether Tinktone starts at login, then click Finish.

Steps that need the mic at hand can be skipped. To run the guide again,
open Settings → General and click Show Setup Guide.

Tinktone now listens in the menu bar. Dictate into TextEdit for a first
real test. Settings → Privacy lists apps that never receive dictation;
Tinktone is always one of them. Use Pause Listening in the menu to stop
listening.
