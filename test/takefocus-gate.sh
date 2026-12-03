#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The desktop does not take the foreground when the window manager offers it the focus while a
# program's activation is on its way (patches/sg/8323; ledger i1415). The session's compositor gives
# the X focus back to the virtual desktop when a program's window in it is hidden or destroyed; if
# Wine's foreground was nobody at that moment -- a program activating its next window across
# threads -- the desktop took the foreground, ahead of the program: Notepad++'s Find in Files left
# the desktop in front and its own window inactive. The desktop takes the X focus only; the
# program's window then comes to the front. An explorer shell desktop under Xvfb;
# test/takefocus-probe.c, test/takefocus-send.c (sends WM_TAKE_FOCUS as a window manager).
#   WINE=/opt/wine-sg/bin/wine test/takefocus-gate.sh
# Mutant: SG_MUTANT_DESKTOP_TAKES_PENDING_FG (dlls/winex11.drv/event.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for t in Xvfb xdotool x86_64-w64-mingw32-gcc cc; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -r /usr/include/X11/Xlib.h ] || { echo "SKIP: needs libx11-dev"; exit 77; }
DPY=${SG_TAKEFOCUS_DPY:-148}; XP=""
T=$(mktemp -d /var/tmp/sg-takefocus.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree,mshtml=" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/takefocus-probe.exe" "$HERE/takefocus-probe.c" -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
TMPDIR=/var/tmp cc -O1 -o "$T/takefocus-send" "$HERE/takefocus-send.c" -lX11 || { echo "FAIL  sender did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x800 /f >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
cp "$T/takefocus-probe.exe" "$WINEPREFIX/drive_c/"
cd "$WINEPREFIX/drive_c" || exit 1
"$WINE" explorer /desktop=shell,1280x800 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3
DESK=$(xdotool search --name 'Wine Desktop' 2>/dev/null | head -1)
[ -n "$DESK" ] || { echo "FAIL  no virtual desktop window"; exit 1; }
timeout -s KILL 90 "$WINE" takefocus-probe.exe 'C:\ready' 'C:\go' > "$T/probe.out" 2>/dev/null &
PP=$!
i=0; while [ ! -e "$WINEPREFIX/drive_c/ready" ] && [ $i -lt 100 ]; do sleep 0.2; i=$((i + 1)); done
"$T/takefocus-send" "$DESK"
touch "$WINEPREFIX/drive_c/go"
wait "$PP"
out=$(tr -d '\r' < "$T/probe.out")
printf '%s\n' "$out" | sed 's/^/      /'
v() { printf '%s\n' "$out" | sed -n "s/^$1: //p"; }
[ "$(v front)" = "foreground=program" ] && [ "$(v pending)" = "foreground=none" ] \
    && echo "PASS  the program in front, then its activation pending (foreground nobody)" \
    || { echo "FAIL  setup: front=$(v front) pending=$(v pending)"; RC=1; }
[ "$(v offered)" = "foreground=none" ] \
    && echo "PASS  the desktop offered the focus: it did not take the foreground" \
    || { echo "FAIL  the desktop offered the focus: $(v offered)"; RC=1; }
[ "$(v after)" = "foreground=program" ] \
    && echo "PASS  the program's window then in front" \
    || { echo "FAIL  after: $(v after)"; RC=1; }
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
