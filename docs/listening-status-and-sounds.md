# Listening status and sounds

What Tinktone shows while it listens, and when it plays a sound.

## Status menu

The status menu groups listening status and the primary command, followed
by Settings and finally Quit. This applies Apple's [menu bar conventions](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)
to a menu bar extra.

## Listening status

When listening is enabled, General shows the selected input, its status and Reconnect Audio.
When paused, the status row shows only a red dot and Paused. If capture stalls
for eight seconds, Tinktone attempts to reconnect once. Reconnect Audio restarts capture
manually. A disconnected device is detected again when it returns. Use
Open Settings for missing permissions. The menu bar shows the last activity.

## Alert sound

Under Audio, choose an alert sound and click the play icon to preview it.
Tink, one of the macOS system sounds, is the default. Choose None for silence. Automatic feedback plays only
after posting a nonempty dictation result to the active app. macOS does not
confirm whether the recipient accepted the simulated keystrokes. Macros,
shortcuts, blocked output, and failed recognition do not trigger this alert.
