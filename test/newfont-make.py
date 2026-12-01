#!/usr/bin/env python3
"""newfont-make.py SRC DEST FAMILY: a copy of the TrueType font SRC named FAMILY (test/newfont-gate.sh)."""
import sys
from fontTools.ttLib import TTFont

src, dest, family = sys.argv[1:4]
font = TTFont(src)
for rec in font["name"].names:
    if rec.nameID in (1, 16):
        rec.string = family
    elif rec.nameID == 4:
        rec.string = family
    elif rec.nameID == 6:
        rec.string = family.replace(" ", "")
    elif rec.nameID == 3:
        rec.string = family + " test"
font.save(dest)
