#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A window stays on its monitor when the displays are rearranged (patches/sg/8610; GitHub #17,
# ledger i1331), as on Windows. QA VM ONLY: it starts a headless sg-compositor (never on a
# machine someone works on).
#
# Moving a display from the right of the main one to its left, Windows keeps the windows on the
# main display where they are and moves those on the other display with it. The shell placed
# windows again (9972) but knew two monitors alike (no EDID here, as two monitors of a model) by
# their order from left to right -- which rearranging changes: every window went to the other
# display, at its old place there. A headless compositor, the main display 2560x1440 at 0,0 (the
# X server's primary output) and a 1920x1080 one right of it, the shell's desktop over both:
#   1. a window on the main display (300,200) is still there, at the same place, after the
#      1920x1080 display is moved to the left of the main one (it went to that display, at
#      -1620,200)
#   2. a window on the 1920x1080 display (440 from its left edge) went with it: at -1480,300
#   3. a Linux program's window (framed by the shell) on the 1920x1080 display went with it too
#   4. moved back to the right: both windows are back where they were
#
#   SG_QA_VM=1 WINE=/opt/wine-sg/bin/wine test/monarrange-gate.sh
#   SG_COMPOSITOR_BUILD=<dir with sg-compositor> (default: the installed one)
#   SG_PREBUILT=<dir with fake-lockctl, monleft-app, probe.exe, linuxembed-probe.exe>: a QA VM
#     has no compilers (probe.exe: pmscale-probe.c)
# Mutant: SG_MUTANT_MONITORS_BY_PLACE (programs/explorer/desktop.c) fails 1, 2, 3.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
need="xwininfo xrandr wlr-randr"; [ -z "${SG_PREBUILT:-}" ] && need="$need cc $MINGW"
for t in $need; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
COMP=${SG_COMPOSITOR_BUILD:+$SG_COMPOSITOR_BUILD/sg-compositor}
COMP=${COMP:-$(command -v sg-compositor)}
[ -x "$COMP" ] || { echo "SKIP: no sg-compositor"; exit 77; }
# a QA VM's, never a desktop someone works at
if [ -z "${SG_QA_VM:-}" ]; then echo "SKIP: QA VM only (SG_QA_VM=1)"; exit 77; fi
RC=0; PIDS=
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; RC=1; }
T=$(mktemp -d /var/tmp/sg-monarrange.XXXXXX); chmod 700 "$T"
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    for p in $PIDS; do pkill -P "$p" 2>/dev/null; kill "$p" 2>/dev/null; done; sleep 1
    for p in $PIDS; do kill -KILL "$p" 2>/dev/null; done
    sg_kill_prefix "$T/prefix" 2>/dev/null
    [ -n "${KEEP:-}" ] && echo "kept $T" || rm -rf "$T"
}
trap cleanup EXIT INT TERM
if [ -n "${SG_PREBUILT:-}" ]; then
    for f in fake-lockctl monleft-app probe.exe linuxembed-probe.exe; do
        cp "$SG_PREBUILT/$f" "$T/" || { echo "FAIL  no prebuilt $f"; exit 1; }
    done
else
    { cc -O2 -o "$T/fake-lockctl" "$HERE/fake-lockctl.c" && cc -O2 -o "$T/monleft-app" "$HERE/monleft-app.c" -lX11 &&
      TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/probe.exe" "$HERE/pmscale-probe.c" -lshcore -luser32 &&
      TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/linuxembed-probe.exe" "$HERE/linuxembed-probe.c"; } ||
        { echo "FAIL  the test programs did not build"; exit 1; }
fi

unset DISPLAY WAYLAND_DISPLAY XAUTHORITY SESSION_MANAGER
mkdir -p "$T/prefix" "$T/cx" "$T/run"; chmod 700 "$T/cx" "$T/run"
# every display at 96 DPI (9971 would give the 1440p one 125%): the probes are not DPI aware
export SG_LOGPIXELS=96
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winewayland.drv=d" WINESERVER
XDG_RUNTIME_DIR="$T/cx" WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=2 WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman \
    "$COMP" -L "$T/p.sock" -C "$T/c.sock" -U "$(id -u)" -- \
    sh -c "echo \$WAYLAND_DISPLAY > $T/wl; echo \$DISPLAY > $T/disp; exec sleep 1200" >>"$T/comp.log" 2>&1 &
PIDS="$PIDS $!"
i=0; while [ ! -s "$T/disp" ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
DISPLAY=$(cat "$T/disp" 2>/dev/null); export DISPLAY
case "$DISPLAY" in ""|:0) echo "FAIL  no display from the compositor"; cat "$T/comp.log"; exit 1 ;; esac
# a client on the X server all along: Xwayland ends ten seconds after its last client goes, and
# the primary output set below with it
xprop -root -spy >/dev/null 2>&1 & PIDS="$PIDS $!"
WL=$(cat "$T/wl")
randr() { XDG_RUNTIME_DIR="$T/cx" WAYLAND_DISPLAY=$WL wlr-randr "$@" >>"$T/comp.log" 2>&1; }
OUTS=$(XDG_RUNTIME_DIR="$T/cx" WAYLAND_DISPLAY=$WL wlr-randr | awk '/^[^ ]/ {print $1}')
OM=$(echo "$OUTS" | sed -n 1p); OS=$(echo "$OUTS" | sed -n 2p)
randr --output "$OM" --custom-mode 2560x1440 --pos 0,0 --output "$OS" --custom-mode 1920x1080 --pos 2560,0
sleep 2
# the main display, as Settings keeps it (sg-settingsctl display layout)
xrandr --output "$OM" --primary 2>>"$T/comp.log"
case "$(xwininfo -root 2>/dev/null | awk '/Width:/ {w=$2} /Height:/ {h=$2} END {print w "x" h}')" in
    4480x1440) ;;
    *) echo "SKIP: the compositor did not make the two outputs"; exit 77 ;;
esac
export XDG_RUNTIME_DIR="$T/run"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d x11 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v HostMonitors /d Y /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 4480x1440 /f >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe.exe" "$T/linuxembed-probe.exe" "$WINEPREFIX/drive_c/"
export SG_LOCK_CONTROL=/nonexistent SG_LOCKCTL="$T/fake-lockctl" SG_FAKE_DIR="$T"
printf 'END\n' > "$T/list"
"$WINE" explorer /desktop=shell,4480x1440 > "$T/explorer.out" 2>&1 & PIDS="$PIDS $!"
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 4
cd "$WINEPREFIX/drive_c" || exit 1
probe() { "$WINE" probe.exe "$@" 2>/dev/null | tr -d '\r'; }
where() { probe where "$1" | sed -n 's/^AT //p'; }
lrect() { "$WINE" linuxembed-probe.exe rect SgLinuxWindow "$1" 2>/dev/null | tr -d '\r'; }

probe pin 'Arrange A' 300 200 600 400 300 >/dev/null 2>&1 &
probe pin 'Arrange B' 3000 300 600 400 300 >/dev/null 2>&1 &
# a Linux program's window, framed by the shell, put on the 1920x1080 display
"$T/monleft-app" ArrangeTerm "$T/app.log" 300 & PIDS="$PIDS $!"
i=0; while ! grep -q '^ArrangeTerm ' "$T/app.log" 2>/dev/null && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
sleep 1
awk '{printf "%d shown - monarrange\t%s\n", $2, $1} END {print "END"}' "$T/app.log" > "$T/list"
i=0; while ! lrect ArrangeTerm | grep -q '^-\?[0-9]' && [ $i -lt 30 ]; do sleep 0.5; i=$((i + 1)); done
sleep 2
"$WINE" linuxembed-probe.exe move SgLinuxWindow ArrangeTerm 3100 500 600 400 >/dev/null 2>&1
i=0; while [ -z "$(where 'Arrange B')" ] && [ $i -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3
A0=$(where 'Arrange A'); B0=$(where 'Arrange B'); L0=$(lrect ArrangeTerm)
echo "      before: A $A0, B $B0, Linux $L0; $(probe list | grep '^MON' | tr '\n' ';')"

# the 1920x1080 display to the left of the main one, as Settings does it
randr --output "$OS" --pos 0,0 --output "$OM" --pos 1920,0
xrandr --output "$OM" --primary 2>>"$T/comp.log"
i=0; while ! probe list | grep -q '^MON .* -1920 0 0 1080' && [ $i -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
sleep 4
A1=$(where 'Arrange A'); B1=$(where 'Arrange B'); L1=$(lrect ArrangeTerm)
echo "      left: A $A1, B $B1, Linux $L1; $(probe list | grep '^MON' | tr '\n' ';')"
[ "$A1" = "$A0" ] && pass "1. the window on the main display stayed where it was ($A1)" ||
    fail "1. the window on the main display moved: $A0 -> '$A1' (want it unchanged)"
[ "$B1" = "-1480 300 -880 700" ] && pass "2. the window on the moved display went with it ($B0 -> $B1)" ||
    fail "2. the window on the moved display: $B0 -> '$B1', want -1480 300 -880 700"
# shellcheck disable=SC2086
set -- $L0 0 0 0 0; lx=$1
# shellcheck disable=SC2086
set -- $L1 0 0 0 0
[ "$1" = $((lx - 4480)) ] && pass "3. the framed Linux window went with its display ($L0 -> $L1)" ||
    fail "3. the framed Linux window: $L0 -> '$L1', want its left at $((lx - 4480))"

# and back to the right
randr --output "$OM" --pos 0,0 --output "$OS" --pos 2560,0
xrandr --output "$OM" --primary 2>>"$T/comp.log"
i=0; while ! probe list | grep -q '^MON .* 2560 0 4480 1080' && [ $i -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
sleep 4
A2=$(where 'Arrange A'); B2=$(where 'Arrange B')
[ "$A2" = "$A0" ] && [ "$B2" = "$B0" ] && pass "4. moved back to the right: both windows back where they were ($A2; $B2)" ||
    fail "4. moved back: A '$A2' (was $A0), B '$B2' (was $B0)"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
