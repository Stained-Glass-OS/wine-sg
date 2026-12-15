#!/usr/bin/env python3
"""A virtual flight stick with a rudder (ABS_X, ABS_Y, ABS_RUDDER, a trigger; 1209:5254) on /dev/uinput, for
test/dinputrudder-gate.sh. winebus makes ABS_RUDDER the HID simulation rudder. Prints "created", runs until killed."""
import os, struct, fcntl, time
fd=os.open('/dev/uinput',os.O_WRONLY|os.O_NONBLOCK)
io=lambda r,v: fcntl.ioctl(fd,r,v)
io(0x40045564,1); io(0x40045564,3)                 # EV_KEY, EV_ABS
for k in (0x120,0x121,0x122,0x123): io(0x40045565,k)   # BTN_TRIGGER, BTN_THUMB, BTN_THUMB2, BTN_TOP
axes=(0,1,7)                                       # ABS_X, ABS_Y, ABS_RUDDER
for a in axes: io(0x40045567,a)
io(0x405c5503,struct.pack('HHHH80sI',0x03,0x1209,0x5254,0x0100,b'SG Test Rudder Stick',0))
for a in axes: io(0x401c5504,struct.pack('H2x6i',a,0,0,1023,0,0,0))
io(0x5501,0)
print('created',flush=True)
while True: time.sleep(1)
