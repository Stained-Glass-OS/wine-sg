#!/usr/bin/env python3
"""A taskbar preview goes when the pointer moves from the button onto an administrator's window (i1818).
That window is on an X server of its own: no WM_MOUSELEAVE reached explorer, GetCursorPos stayed on the
button, and the preview stayed up. Runs on the host against a QA VM with someone signed in and the
Registry Editor open at the top left as the only window, 1920x1080:
    elevpreview-gate.py QMP-SOCKET
  1. the pointer rests on its taskbar button: the preview is up
  2. straight onto the window: gone within 1.5 s
  3. back on the button: up again; onto the bare desktop: gone
Mutant: explorer -DSG_MUTANT_THUMB_STAYS_AWAY fails 2."""
import sys, time, os, tempfile
sys.path.insert(0, os.environ.get("SG_IMAGE_TEST", "/home/david/Stained-Glass-OS/sg-image/test"))
from qmp import QMP
from PIL import Image, ImageChops
q = QMP(sys.argv[1]); rc = 0
BUTTON, WINDOW, DESK = (300, 1056), (700, 400), (1700, 600)
def go(x, y):
    for p in ((x - 6, y - 4), (x, y)):
        q.command("input-send-event", events=[{"type": "abs", "data": {"axis": a, "value": v * 32767 // (n - 1)}} for a, v, n in (("x", p[0], 1920), ("y", p[1], 1080))])
        time.sleep(.1)
def shot():
    f = tempfile.mktemp(suffix=".png", dir="/var/tmp"); q.command("screendump", filename=f, format="png"); time.sleep(.3)
    im = Image.open(f).convert("RGB").crop((200, 870, 460, 1025)); os.unlink(f); return im
def up():      # the preview's area against the empty desktop's
    d = ImageChops.difference(shot(), empty).convert("L"); return sum(1 for v in d.getdata() if v > 12) > 5000
def check(ok, what):
    global rc
    print(("PASS  " if ok else "FAIL  ") + what); rc |= not ok
go(*DESK); time.sleep(2); empty = shot()
go(*BUTTON); time.sleep(2.5); check(up(), "resting on the button: its preview is up")
go(*WINDOW); time.sleep(1.5); check(not up(), "straight onto the administrator's window: the preview goes")
go(*DESK); time.sleep(1.5); go(*BUTTON); time.sleep(2.5); check(up(), "back on the button: up again")
go(*DESK); time.sleep(1.5); check(not up(), "onto the desktop: gone, as before")
print("RESULT: " + ("FAIL" if rc else "PASS")); sys.exit(rc)
