# Runs once at power-on, before code.py: names the mic and its disk on USB, opens the settings
# port next to the serial console, and turns off the USB MIDI and HID devices CircuitPython offers
# by default, which the firmware doesn't use (ADR 8). A change here takes effect only at the next
# power-on: a reset from software switches this mic off, and fully squeezing the handle switches
# it on again.

import storage
import supervisor
import usb_cdc
import usb_hid
import usb_midi

DISK_NAME = "TINKTONE"

supervisor.set_usb_identification(manufacturer="Teenage Engineering", product="EP-2350 FX MIC")
# macOS hangs each port's file (/dev/cu.usbmodem...) under its data interface, so Tinktone finds
# the settings port by the name "Tinktone Settings".
usb_cdc.set_names(
    console_control_interface_name="Tinktone Console Control",
    console_data_interface_name="Tinktone Console",
    data_control_interface_name="Tinktone Settings Control",
    data_data_interface_name="Tinktone Settings",
)
usb_cdc.enable(console=True, data=True)
usb_midi.disable()
usb_hid.disable()

# Renaming writes to the disk, so only when the name differs. The disk stays writable for the Mac
# and read-only for code.py.
if storage.getmount("/").label != DISK_NAME:
    storage.remount("/", readonly=False)
    storage.getmount("/").label = DISK_NAME
    storage.remount("/", readonly=True)
