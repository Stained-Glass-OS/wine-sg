#!/usr/bin/env python3
"""A HID flight stick with a simulation rudder (X, Y, Simulation Rudder, one button; 1209:5254, "SG Test
Rudder Stick") made through /dev/uhid, for test/dinputrudder-gate.sh: a real HID device with its own report
descriptor (a hidraw node), as a USB stick is -- uinput devices have none, and winebus's evdev and SDL
backends report every stick as a gamepad / generic axes. Prints "created", runs until killed."""
import os, struct, sys, time
desc = bytes([
    0x05, 0x01, 0x09, 0x04, 0xA1, 0x01,             # Generic Desktop, Joystick, Collection (Application)
    0x05, 0x01, 0x09, 0x30, 0x09, 0x31,             #   X, Y
    0x15, 0x00, 0x26, 0xFF, 0x00, 0x75, 0x08, 0x95, 0x02, 0x81, 0x02,
    0x05, 0x02, 0x09, 0xBA,                         #   Simulation Controls, Rudder
    0x75, 0x08, 0x95, 0x01, 0x81, 0x02,
    0x05, 0x09, 0x19, 0x01, 0x29, 0x01, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x01, 0x81, 0x02,  # 1 button
    0x75, 0x07, 0x95, 0x01, 0x81, 0x03,             #   padding
    0xC0])
UHID_CREATE2, UHID_DESTROY = 11, 1
ev = struct.pack('<I128s64s64sHHIIII4096s', UHID_CREATE2, b'SG Test Rudder Stick', b'sg-gate', b'',
                 len(desc), 0x03, 0x1209, 0x5254, 0x0100, 0, desc)
fd = os.open('/dev/uhid', os.O_RDWR)
os.write(fd, ev)
print('created', flush=True)
try:
    while True:
        os.read(fd, 4380)   # the kernel's events (start, open, close): nothing to answer
except KeyboardInterrupt:
    pass
finally:
    os.write(fd, struct.pack('<I', UHID_DESTROY) + bytes(4376))
