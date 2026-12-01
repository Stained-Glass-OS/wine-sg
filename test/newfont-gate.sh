#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A font added to a fonts folder Wine reads (its data directory's, which wine-sg and sg-shell install
# into, or HKCU\Software\Wine\Fonts' Path) reaches DirectWrite in the next program, as a font installed
# on Windows does (patches/sg/8621; ledger i1233). GDI scans those folders in every process, but
# DirectWrite's system collection lists the fonts in HKLM's Fonts key, which was brought up to date
# only by the first process of a wineserver's life: the machine's runs for good, so a font an update
# brought reached Chromium-based programs only after a reboot.
# With a persistent server, test/newfont-probe.c asks for the family "SG Newfont Probe":
#  1. before the font is there: neither DirectWrite nor GDI knows it
#  2. the font (a renamed copy of DejaVu Sans, test/newfont-make.py) copied into the folder: the next
#     program finds it in GDI and in DirectWrite's system collection; HKLM's Fonts key lists it
#  3. a 32-bit program then finds it too, and leaves HKLM's Fonts key as it was (a WoW64 process sees
#     none of these fonts when it starts: brought up to date by it, the key lost them all)
#  4. the font removed again: DirectWrite no longer lists it, nor HKLM
# Mutant: SG_MUTANT_FONTS_ONCE_PER_SERVER (win32u/font.c): 2 fails.
#   WINE=/opt/wine-sg/bin/wine test/newfont-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
SRC="${SG_NEWFONT_SRC:-/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf}"
command -v "$MINGW" >/dev/null && command -v i686-w64-mingw32-gcc >/dev/null || { echo "SKIP: mingw-w64 not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
[ -f "$SRC" ] || { echo "SKIP: no $SRC to make the test font from"; exit 77; }
python3 -c 'import fontTools' 2>/dev/null || { echo "SKIP: needs python3-fonttools"; exit 77; }
unset DISPLAY WAYLAND_DISPLAY
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
T=$(mktemp -d /var/tmp/sg-newfont.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -municode -o "$T/newfont-probe.exe" "$HERE/newfont-probe.c" -ldwrite -luuid -lgdi32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
TMPDIR=/var/tmp i686-w64-mingw32-gcc -O1 -municode -o "$T/newfont-probe32.exe" "$HERE/newfont-probe.c" -ldwrite -luuid -lgdi32 -luser32 \
    || { echo "FAIL  32-bit probe did not build"; exit 1; }
python3 "$HERE/newfont-make.py" "$SRC" "$T/sgnewfont.ttf" "SG Newfont Probe" || { echo "FAIL  test font not made"; exit 1; }
mkdir -p "$WINEPREFIX" "$T/fonts"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Fonts' /v Path /d "Z:$(printf '%s' "$T/fonts" | tr / '\\')" /f >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/newfont-probe.exe" "$T/newfont-probe32.exe" "$WINEPREFIX/drive_c/"
# a server that lives through all the programs below, as the machine's does
"$WINESERVER" -p
probe() { timeout -s KILL 180 "$WINE" 'C:\newfont-probe.exe' 'SG Newfont Probe' 2>/dev/null | tr -d '\r' | tr '\n' ' '; }
probe32() { timeout -s KILL 180 "$WINE" 'C:\newfont-probe32.exe' 'SG Newfont Probe' 2>/dev/null | tr -d '\r' | tr '\n' ' '; }
nfonts() { "$WINE" reg query 'HKLM\Software\Microsoft\Windows NT\CurrentVersion\Fonts' 2>/dev/null | grep -c REG_SZ; }
hklm() { "$WINE" reg query 'HKLM\Software\Microsoft\Windows NT\CurrentVersion\Fonts' /v 'SG Newfont Probe (TrueType)' >/dev/null 2>&1 && echo 1 || echo 0; }

r=$(probe)
[ "$r" = "DWRITE 0 GDI 0 " ] && pass "before the font is there, neither DirectWrite nor GDI knows it" || fail "before: $r"
cp "$T/sgnewfont.ttf" "$T/fonts/"
r=$(probe)
case "$r" in *"GDI 1"*) pass "the font copied in: the next program finds it in GDI" ;; *) fail "GDI after the copy: $r" ;; esac
case "$r" in "DWRITE 1"*) pass "...and in DirectWrite's system collection, with the same server" ;; *) fail "DirectWrite after the copy: $r" ;; esac
[ "$(hklm)" = 1 ] && pass "...HKLM's Fonts key lists it" || fail "HKLM's Fonts key does not list it"
n1=$(nfonts)
r=$(probe32)
case "$r" in "DWRITE 1 GDI 1"*) pass "a 32-bit program finds it too" ;; *) fail "32-bit program: $r" ;; esac
n2=$(nfonts)
[ "$n2" = "$n1" ] && pass "...and leaves HKLM's Fonts key as it was ($n2 fonts)" || fail "after the 32-bit program HKLM's Fonts key has $n2 fonts, $n1 before"
rm -f "$T/fonts/sgnewfont.ttf"
r=$(probe)
[ "$r" = "DWRITE 0 GDI 0 " ] && [ "$(hklm)" = 0 ] && pass "the font removed: DirectWrite and HKLM no longer list it" || fail "after removing: $r, HKLM $(hklm)"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
