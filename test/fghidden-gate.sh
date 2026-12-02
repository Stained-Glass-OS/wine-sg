#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The window activated as another thread's goes is not a hidden one (patches/sg/8322; ledger i1415).
# Notepad++'s Find in Files: its progress window (another thread) closed, the system chose the Find
# dialog to activate, and the main thread hid the dialog before it took the activation -- the hidden
# dialog stayed in front and active (the main window's caption grey, its keys going nowhere), then
# the desktop. As on Windows, a window hidden is not where the activation lands: its owner is.
# test/fghidden-probe.c under Xvfb.
#   WINE=/opt/wine-sg/bin/wine test/fghidden-gate.sh
# Mutant: SG_MUTANT_FG_HIDDEN_OTHER (dlls/win32u/message.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
RC=0; DPY=${SG_FGHID_DPY:-139}; XP=""
T=$(mktemp -d /var/tmp/sg-fghidden.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/fghidden-probe.exe" "$HERE/fghidden-probe.c" -luser32 -lgdi32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/fghidden-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
if printf '%s\n' "$out" | grep -qx 'progress: foreground=progress'; then
    echo "PASS  the progress window (another thread) in front"
else echo "FAIL  setup: $(printf '%s' "$out" | head -1)"; RC=1; fi
case "$(printf '%s\n' "$out" | sed -n 's/^after: //p')" in
    "foreground=main visible=1 active=main") echo "PASS  it closed and the dialog was hidden: the main window in front and active" ;;
    *) echo "FAIL  after: $(printf '%s\n' "$out" | sed -n 's/^after: //p')"; RC=1 ;;
esac
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
