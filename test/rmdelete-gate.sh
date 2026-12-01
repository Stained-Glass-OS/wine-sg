#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Delete on a removable drive (David 2026-12-01: a big file on an SD card took minutes behind a
# progress bar). Windows has no Recycle Bin on a removable drive (a USB stick, an SD card) or a
# CD/DVD: what is deleted there is deleted for good at once, and File Explorer's Delete asks
# first ("permanently delete?"). Wine moved it to the Recycle Bin in the home folder, copying
# the whole file across filesystems.
#  1. a file on a removable drive (E:, Wine's drive type "floppy": DRIVE_REMOVABLE) deleted with
#     FOF_ALLOWUNDO is gone, and not in the Trash;
#  2. as File Explorer deletes (FOF_WANTNUKEWARNING) it is asked first: unanswered, it stays;
#  3. a file on the system drive still goes to the Recycle Bin.
#
#   WINE=/opt/wine-sg/bin/wine test/rmdelete-gate.sh
#   SG_MUTANT_RECYCLE_REMOVABLE (dlls/shell32/shlfileop.c): checks 1 and 2 fail
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: Xvfb not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-rmdelete.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
XP=
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -municode -o "$T/probe.exe" "$HERE/rmdelete-probe.c" -lshell32 || { fail "probe did not build"; exit 1; }
# the confirmation is a window: a display of its own (never the person's)
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
mkdir -p "$T/sd"
ln -sfn "$T/sd" "$WINEPREFIX/dosdevices/e:"
"$WINE" reg add 'HKLM\Software\Wine\Drives' /v e: /d floppy /f >/dev/null 2>&1
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
TR="$XDG_DATA_HOME/Trash"
[ -n "${XDG_DATA_HOME:-}" ] || TR="$HOME/.local/share/Trash"

# 1
head -c 16777216 /dev/zero > "$T/sd/big.bin"
out=$(timeout -s KILL 120 "$WINE" 'C:\probe.exe' 'E:\big.bin' 2>/dev/null | tr -d '\r' | tr '\n' ' ')
echo "      $out"
case "$out" in *"type 2 "*) ;; *) echo "SKIP: E: is not a removable drive here ($out)"; exit 77 ;; esac
if [ -e "$T/sd/big.bin" ]; then fail "the file on the removable drive is still there"
elif find "$HOME" "$T/sd" -name 'big.bin*' 2>/dev/null | grep -q .; then
    fail "it went to a Recycle Bin (copied): $(find "$HOME" "$T/sd" -name 'big.bin*' 2>/dev/null | head -2 | tr '\n' ' ')"
else pass "a file on a removable drive is deleted for good at once, not copied into the Recycle Bin"; fi

# 2
echo x > "$T/sd/asked.txt"
timeout -s KILL 20 "$WINE" 'C:\probe.exe' 'E:\asked.txt' ask >/dev/null 2>&1
[ -f "$T/sd/asked.txt" ] && pass "File Explorer's Delete there asks first (unanswered, the file stays)" \
    || fail "deleted for good without asking"
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w

# 3
echo y > "$WINEPREFIX/drive_c/users/Public/fixed.txt"
out=$(timeout -s KILL 60 "$WINE" 'C:\probe.exe' 'C:\users\Public\fixed.txt' 2>/dev/null | tr -d '\r' | tr '\n' ' ')
echo "      $out"
n=$(find "$HOME" -path '*Trash/files/fixed.txt' 2>/dev/null | wc -l)
[ "$n" -ge 1 ] && pass "a file on the system drive still goes to the Recycle Bin" || fail "not in the Recycle Bin ($out)"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
