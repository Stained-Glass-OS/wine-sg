#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A process renders into another process's window through Vulkan
# (patches/sg/0586). Chromium's GPU process draws into the browser's window:
# its swap chain for another process's top-level or child window failed
# ("Failed to allocate client window"), so Chrome and Edge fell back to
# software compositing. The probe's host makes a window with a child; a
# second process makes a Direct3D 11 (DXVK: Vulkan) swap chain for each and
# presents. Xvfb shows nothing of a Vulkan surface, so the gate asks whether
# the swap chain was made (render=0), not what it drew.
# "frame": the host's window gains a caption after the other process made its
# surface (Opera's "Quit Opera?" dialog); the other process's X window must
# move to the new client area, or clicks land 20-odd pixels from what is
# drawn. Mutant SG_MUTANT_FOREIGN_CLIENT_STAYS (window.c) must fail it ("still").
# Mutant SG_MUTANT_FOREIGN_UPSTREAM (winex11 window.c + init.c, Wine 12 as
# upstream has it) must fail "lone": nothing is drawn in a top-level with no
# child window. (A window with child windows is drawn offscreen and copied
# at each present, for its own process's frames too, so its last frame stays
# where it was drawn until the next present: not checked here.)
# "race": the caption comes while the other process is making its surface,
# after it read where the client area was (a preloaded library widens that
# moment, xproc-vk-late.c); the window must still end up over the client area.
# "loses": the same with a window that loses its caption (5962). Mutant
# SG_MUTANT_SURFACE_PLACE_FORGOTTEN (winex11 init.c) must fail it.
# Where the X server shows the Vulkan surface (Wine 12: the other process's
# client surface), the probe also reads the screen: red in the client area
# and not over the caption ("drawn client=1 caption=0") passes; otherwise the
# other process's X window's place is compared with the client area's.
#
#   WINE=/opt/wine-sg/bin/wine DXVK=/opt/sg-d3d/dxvk/x64 test/xproc-vk-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
DXVK="${DXVK:-/opt/sg-d3d/dxvk/x64}"
MINGWXX="${MINGWXX:-x86_64-w64-mingw32-g++}"
for t in Xvfb xwininfo gcc "$MINGWXX"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
[ -f "$DXVK/dxgi.dll" ] && [ -f "$DXVK/d3d11.dll" ] || { echo "SKIP: no DXVK at $DXVK"; exit 77; }
T=$(mktemp -d /var/tmp/sg-xprocvk.XXXXXX); XP=
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINESERVER DXVK_LOG_LEVEL=none
export WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;dxgi,d3d11=n"
trap '"$WINESERVER" -k 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGWXX" -O2 -static -o "$T/xproc-vk-probe.exe" "$HERE/xproc-vk-probe.cpp" -ld3d11 -ldxgi -lgdi32 || { echo "FAIL  probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x700x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
cp "$DXVK/dxgi.dll" "$DXVK/d3d11.dll" "$WINEPREFIX/drive_c/windows/system32/"
cp "$T/xproc-vk-probe.exe" "$WINEPREFIX/drive_c/"
cd "$WINEPREFIX/drive_c"
fail=0
for m in child top; do
    out=$(timeout 60 "$WINE" 'C:\xproc-vk-probe.exe' host $m 2>/dev/null | tr -d '\r' | grep '^xproc=')
    echo "      $m: $out"
    case "$out" in
    *render=0) echo "PASS  another process's swap chain for the $m window" ;;
    *render=2*) echo "SKIP: no Direct3D 11 device (Vulkan)"; exit 77 ;;
    *) echo "FAIL  another process could not make a swap chain for the $m window"; fail=1 ;;
    esac
done
# no window manager: Wine draws the caption itself, so the client area moves
"$WINE" reg add 'HKCU\Software\Wine\X11 Driver' /v Decorated /d N /f >/dev/null 2>&1; "$WINESERVER" -w
# late.so: the render process waits before it makes its client window, after it read where the client area is
gcc -shared -fPIC -O1 -o "$T/late.so" "$HERE/xproc-vk-late.c" -ldl 2>/dev/null || { echo "FAIL  the preload library did not build"; exit 1; }
# frame_case MODE WHAT WAIT [DELAY]: the host's caption comes after (frame) or while (race)
# the other process makes its surface
frame_case() {
    env ${4:+SG_LATE_WINDOW_MS=$4 LD_PRELOAD="$T/late.so"} timeout 60 "$WINE" 'C:\xproc-vk-probe.exe' host "$1" > "$T/$1.out" 2>/dev/null & FP=$!
    i=0; while ! grep -q '^frame' "$T/$1.out" 2>/dev/null && [ $i -lt 200 ]; do sleep 0.1; i=$((i + 1)); done
    sleep "$3"
    want=$(tr -d '\r' < "$T/$1.out" | sed -n 's/^frame red=[01] offset=\([0-9]*\),\([0-9]*\)$/+\1+\2/p')
    got=$(xwininfo -root -tree 2>/dev/null | grep -A3 '"xproc"' | sed -n 's/^ *0x[0-9a-f]* (has no name): ()  [0-9]*x[0-9]*\(+[0-9]*+[0-9]*\) .*/\1/p' | head -1)
    wait "$FP"
    drawn=$(tr -d '\r' < "$T/$1.out" | sed -n 's/^drawn client=\([01]\) caption=\([01]\)$/\1\2/p')
    echo "      $1: $(tr -d '\r' < "$T/$1.out" | tr '\n' ' '), the other process's X window at $got"
    if [ -z "$want" ]; then echo "FAIL  $1: the other process did not present, or the host found no frame"; fail=1
    elif [ "$1" != loses ] && [ "$want" = "+0+0" ]; then echo "FAIL  $1: the caption did not move the client area (no test)"; fail=1
    elif [ "$1" = loses ]; then   # no caption then: the X window's place tells, and the frame's top in the client area
        if [ "$got" = "+0+0" ] && [ "$want" = "+0+0" ]; then echo "PASS  the other process's surface follows the client area when the window loses its frame $2"
        else echo "FAIL  $1: the other process's surface is at $got, the client area at $want"; fail=1; fi
    elif [ "$drawn" = 10 ]; then echo "PASS  the other process's frame is drawn in the client area, not over the caption, when the window gains a frame $2"
    elif [ "$drawn" = 11 ] || [ "$drawn" = 01 ]; then echo "FAIL  $1: the other process's frame is drawn over the caption (client=${drawn%?})"; fail=1
    elif [ "$got" = "$want" ]; then echo "PASS  the other process's surface follows the client area when the window gains a frame $2"
    else echo "FAIL  $1: the other process's surface stayed at $got, the client area is at $want"; fail=1; fi
}
frame_case frame "after it was made" 0.5
# the surface is made 2 s after the other process read the client area
frame_case race "while it is being made" 4 2500
# the client area moves to the X window's corner meanwhile (Wine 12 took that for unmoved)
frame_case loses "while it is being made" 4 2500
# a top-level with no child window (a dialog: Opera's "Quit Opera?"): drawn at all, and where
frame_case lone "with no child window" 0.5
# ... and when the other process stopped presenting before the caption came: its last frame
# moves too (the window's own process moves it)
frame_case still "after its last present" 0.5
[ $fail = 0 ] && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
