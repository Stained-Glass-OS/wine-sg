#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A window comes to the front with an active caption (patches/sg/8321; ledger i1414). A window made
# its thread's active one while another program was in front -- a program started from a terminal
# or by another program -- got WM_NCACTIVATE(FALSE); when it then got the foreground nothing turned
# its caption active (set_active_window does nothing for the window already active), so 7-Zip's and
# KeePass's windows kept a grey title though in front and focused. As on Windows: WM_NCACTIVATE
# TRUE when it comes to the front. test/fgcaption-probe.c under Xvfb.
#   WINE=/opt/wine-sg/bin/wine test/fgcaption-gate.sh
# Mutant: SG_MUTANT_FG_INACTIVE_CAPTION (dlls/win32u/input.c: the first case; message.c: cross).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
RC=0; DPY=${SG_FGCAP_DPY:-138}; XP=""
T=$(mktemp -d /var/tmp/sg-fgcaption.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -municode -o "$T/fgcaption-probe.exe" "$HERE/fgcaption-probe.c" -luser32 -lgdi32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
for mode in "" cross; do
    what=${mode:+"brought forward by another program"}; what=${what:-"taking the foreground itself"}
    echo "-- $what"
    out=$(timeout -s KILL 120 "$WINE" "$T/fgcaption-probe.exe" $mode 2>/dev/null </dev/null | tr -d '\r')
    printf '%s\n' "$out" | sed 's/^/      /'
    if printf '%s\n' "$out" | grep -q '^before: foreground=other caption=inactive '; then
        echo "PASS  active in its thread behind another program: caption inactive"
    else echo "FAIL  setup: $(printf '%s' "$out" | head -1)"; RC=1; fi
    case "$(printf '%s\n' "$out" | sed -n 's/^after: //p')" in
        "foreground=late caption=active ncactivate="[1-9]*) echo "PASS  given the foreground: WM_NCACTIVATE TRUE, the caption active" ;;
        *) echo "FAIL  after the foreground: $(printf '%s\n' "$out" | sed -n 's/^after: //p')"; RC=1 ;;
    esac
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
