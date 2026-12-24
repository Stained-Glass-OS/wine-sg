#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A window dragged onto another display is snapped by the display the pointer is on (GitHub #27's
# layout): a wide window, most of it still on the display it came from, let go well inside the other
# one stays where it is let go; explorer tested the pointer against the window's own display, where it
# was "past" the edge, and snapped it back to that display's half. At the far edge of the other display
# it snaps to that display's half, and at its top it is maximized there. A headless sg-compositor with two
# 1280x720 outputs side by side, as maxmon-gate.sh (so: in a VM, not on a desktop machine).
#   WINE=/opt/wine-sg/bin/wine test/dragdisplay-gate.sh
#   SG_COMPOSITOR_BUILD=<dir with sg-compositor>, or SG_COMPOSITOR_SRC=<checkout> to build one
# Mutant: explorer -DSG_MUTANT_DRAG_SNAP_WINDOWS_DISPLAY (programs/explorer/shellkeys.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
for t in xwininfo xdotool cc "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
SRC="${SG_COMPOSITOR_SRC:-$HERE/../../sg-compositor}"
[ -d "$SRC" ] || SRC="${SG_REAL_HOME:-$HOME}/Stained-Glass-OS/sg-compositor"
RC=0; CP=; XC=
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; RC=1; }
T=$(mktemp -d /var/tmp/sg-dragdisplay.XXXXXX)
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    [ -n "$XC" ] && kill "$XC" 2>/dev/null
    [ -n "$CP" ] && { pkill -P "$CP" 2>/dev/null; kill "$CP" 2>/dev/null; wait "$CP" 2>/dev/null; }
    [ -n "${KEEP:-}" ] && echo "kept $T" || rm -rf "$T"
}
trap cleanup EXIT INT TERM
if [ -n "${SG_COMPOSITOR_BUILD:-}" ] && [ -x "$SG_COMPOSITOR_BUILD/sg-compositor" ]; then
    COMP=$SG_COMPOSITOR_BUILD/sg-compositor
elif [ -d "$SRC" ]; then
    meson setup "$T/comp" "$SRC" -Dman-pages=disabled --buildtype=release >"$T/meson.log" 2>&1 &&
        ninja -C "$T/comp" >"$T/ninja.log" 2>&1 || { tail -20 "$T/meson.log" "$T/ninja.log"; echo "SKIP: cannot build the compositor"; exit 77; }
    COMP=$T/comp/sg-compositor
else
    echo "SKIP: no sg-compositor (SG_COMPOSITOR_BUILD or SG_COMPOSITOR_SRC)"; exit 77
fi
cc -O2 -o "$T/fake-lockctl" "$HERE/fake-lockctl.c" || { echo "FAIL  stand-in did not build"; exit 1; }
TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/probe.exe" "$HERE/vdesk-probe.c" -ldwmapi -lgdi32 -lole32 || { echo "FAIL  probe did not build"; exit 1; }

unset DISPLAY WAYLAND_DISPLAY XAUTHORITY
mkdir -p "$T/prefix" "$T/comp-xdg" "$T/run"; chmod 700 "$T/comp-xdg" "$T/run"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winewayland.drv=d" WINESERVER
XDG_RUNTIME_DIR="$T/comp-xdg" WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=2 WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman \
    "$COMP" -L "$T/priv.sock" -C "$T/ctl.sock" -U "$(id -u)" -- \
    sh -c "echo \$DISPLAY > $T/disp; exec sleep 1200" >>"$T/comp.log" 2>&1 &
CP=$!
i=0; while [ ! -s "$T/disp" ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
DISPLAY=$(cat "$T/disp" 2>/dev/null); export DISPLAY
case "$DISPLAY" in ""|:0) echo "FAIL  no display from the compositor"; cat "$T/comp.log"; exit 1 ;; esac
export XDG_RUNTIME_DIR="$T/run"
sleep 1
case "$(xwininfo -root 2>/dev/null | awk '/Width:/ {w=$2} /Height:/ {h=$2} END {print w "x" h}')" in
    2560x720) ;;
    *) echo "SKIP: the compositor did not make two 1280x720 outputs"; exit 77 ;;
esac
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d x11 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v HostMonitors /d Y /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
printf 'END\n' > "$T/list"
export SG_LOCK_CONTROL=/nonexistent SG_LOCKCTL="$T/fake-lockctl" SG_FAKE_DIR="$T" SG_FAKE_XWLOG="$T/xwlog"
"$WINE" explorer /desktop=shell,2560x720 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 4
cd "$WINEPREFIX/drive_c" || exit 1
R() { "$WINE" probe.exe rect "$1" 2>/dev/null | tr -d '\r' | sed 's/^rect=//; s/ zoomed=/,/; s/ iconic=.*//; s/,/ /g'; }
# go TITLE X Y: TITLE opened on the right display and widened to 1000, taken by its title bar near its left end
# to X,Y on the left display; its rectangle before in $B, after in $A ("left top right bottom zoomed")
go() {
    "$WINE" probe.exe window "$1" 1380 200 >/dev/null 2>&1 &
    sleep 3
    # shellcheck disable=SC2046  # numbers
    set -- "$1" "$2" "$3" $(R "$1")
    xdotool mousemove $(($6 - 2)) 300 mousedown 1; sleep 0.3; xdotool mousemove 2100 300; sleep 0.3; xdotool mousemove 2380 300; sleep 0.5; xdotool mouseup 1; sleep 1
    B=$(R "$1")
    xdotool mousemove $(($4 + 60)) $(($5 + 12)) mousedown 1; sleep 0.3
    xdotool mousemove $(($4 + 40)) 260; sleep 0.3; xdotool mousemove 1240 300; sleep 0.3; xdotool mousemove "$2" "$3"; sleep 1
    xdotool mouseup 1; sleep 1.5
    A=$(R "$1")
    "$WINE" probe.exe closewin "$1" >/dev/null 2>&1; sleep 1
}
go Inside 1100 300
# shellcheck disable=SC2086
set -- $B; w=$(($3 - $1)); h=$(($4 - $2)); [ "$w" -gt 900 ] || fail "the window is only $w wide: $B"
# shellcheck disable=SC2086
set -- $A
[ "$(($3 - $1))x$(($4 - $2))" = "${w}x$h" ] && [ "$1" -gt 1000 ] && [ "$1" -lt 1100 ] \
    && pass "let go inside the other display, most of it still on the first: it stays there ($A)" \
    || fail "let go inside the other display: $A (from $B)"
go Edge 0 300
# shellcheck disable=SC2086
set -- $A
[ "$1 $2 $3" = "0 0 640" ] && pass "at the other display's far edge: that display's half ($A)" || fail "at the far edge: $A"
go Top 1100 0
# shellcheck disable=SC2086
set -- $A
[ "$5" = 1 ] && [ "$1" -ge -10 ] && [ "$1" -le 0 ] && [ "$3" -ge 1280 ] && [ "$3" -le 1290 ] \
    && pass "at the other display's top: maximized on that display ($A)" || fail "at the top: $A"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
