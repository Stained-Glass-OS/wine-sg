#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# WindowFromPoint for a per-monitor aware program on a monitor of another scale (patches/sg/8346, ledger
# i1444, GitHub #30). QA VM ONLY: it starts a headless sg-compositor (never on a machine someone works on).
#
# The report: with a 1080p monitor beside a 1440p one at another scale, the mouse wheel did nothing in
# browsers and Discord in most of the window. Chromium sends a wheel to the window WindowFromPoint finds
# and drops it when there is none; win32u gave the server a per-monitor aware thread's point at the
# main monitor's DPI, so over the other monitor the point was scaled away from the window under it.
#
# A headless compositor with two outputs, 2560x1440 (main, 120 DPI) and 1920x1080 right of it (96 DPI),
# the shell's desktop over both (HostMonitors), a per-monitor v2 program: MonitorFromPoint of a point on
# the 1080p monitor is that monitor; a window placed there maximizes there (it went to the main one); it is
# under every point of it (WindowFromPoint).
#
#   SG_QA_VM=1 WINE=/opt/wine-sg/bin/wine test/wfpdpi-gate.sh
#   SG_PREBUILT=<dir with probe.exe> (a QA VM has no compilers; fake-lockctl too)
# Mutants: SG_MUTANT_WFP_PRIMARY_DPI (dlls/win32u/window.c), SG_MUTANT_MONITOR_PRIMARY_DPI (sysparams.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
# SG_PREBUILT=<dir with probe.exe and fake-lockctl>: a QA VM has no compilers
need="xwininfo wlr-randr"; [ -z "${SG_PREBUILT:-}" ] && need="$need cc $MINGW"
for t in $need; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
COMP=${SG_COMPOSITOR_BUILD:+$SG_COMPOSITOR_BUILD/sg-compositor}
COMP=${COMP:-$(command -v sg-compositor)}
[ -x "$COMP" ] || { echo "SKIP: no sg-compositor"; exit 77; }
# a QA VM's, never a desktop someone works at
if [ -z "${SG_QA_VM:-}" ]; then echo "SKIP: QA VM only (SG_QA_VM=1)"; exit 77; fi
RC=0; CP=
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; RC=1; }
T=$(mktemp -d /var/tmp/sg-wfpdpi.XXXXXX)
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    [ -n "$CP" ] && { pkill -P "$CP" 2>/dev/null; kill "$CP" 2>/dev/null; wait "$CP" 2>/dev/null; }
    [ -n "${KEEP:-}" ] && echo "kept $T" || rm -rf "$T"
}
trap cleanup EXIT INT TERM
if [ -n "${SG_PREBUILT:-}" ]; then
    cp "$SG_PREBUILT/fake-lockctl" "$SG_PREBUILT/probe.exe" "$T/" || { echo "FAIL  no prebuilt probe"; exit 1; }
else
    cc -O2 -o "$T/fake-lockctl" "$HERE/fake-lockctl.c" || { echo "FAIL  stand-in did not build"; exit 1; }
    TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/probe.exe" "$HERE/wfpdpi-probe.c" -lshcore -lgdi32 -luser32 || { echo "FAIL  probe did not build"; exit 1; }
fi

unset DISPLAY WAYLAND_DISPLAY XAUTHORITY
mkdir -p "$T/prefix" "$T/comp-xdg" "$T/run"; chmod 700 "$T/comp-xdg" "$T/run"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winewayland.drv=d" WINESERVER
XDG_RUNTIME_DIR="$T/comp-xdg" WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=2 WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman \
    "$COMP" -L "$T/priv.sock" -C "$T/ctl.sock" -U "$(id -u)" -- \
    sh -c "echo \$WAYLAND_DISPLAY > $T/wl; echo \$DISPLAY > $T/disp; exec sleep 1200" >>"$T/comp.log" 2>&1 &
CP=$!
i=0; while [ ! -s "$T/disp" ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
DISPLAY=$(cat "$T/disp" 2>/dev/null); export DISPLAY
case "$DISPLAY" in ""|:0) echo "FAIL  no display from the compositor"; cat "$T/comp.log"; exit 1 ;; esac
# the two outputs: 2560x1440, and 1920x1080 right of it
WL=$(cat "$T/wl")
OUTS=$(XDG_RUNTIME_DIR="$T/comp-xdg" WAYLAND_DISPLAY=$WL wlr-randr | awk '/^[^ ]/ {print $1}')
O1=$(echo "$OUTS" | sed -n 1p); O2=$(echo "$OUTS" | sed -n 2p)
XDG_RUNTIME_DIR="$T/comp-xdg" WAYLAND_DISPLAY=$WL wlr-randr --output "$O1" --custom-mode 2560x1440 --pos 0,0 \
    --output "$O2" --custom-mode 1920x1080 --pos 2560,0 >>"$T/comp.log" 2>&1
export XDG_RUNTIME_DIR="$T/run"
sleep 2
case "$(xwininfo -root 2>/dev/null | awk '/Width:/ {w=$2} /Height:/ {h=$2} END {print w "x" h}')" in
    4480x1440) ;;
    *) echo "SKIP: the compositor did not make the two outputs ($(xwininfo -root | grep -E 'Width|Height' | tr -d '\n'))"; exit 77 ;;
esac
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d x11 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v HostMonitors /d Y /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Control Panel\Desktop' /v LogPixels /t REG_DWORD /d 120 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Stained Glass\Display' /v AutoLogPixels /t REG_DWORD /d 120 /f >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
export SG_LOCK_CONTROL=/nonexistent SG_LOCKCTL="$T/fake-lockctl" SG_FAKE_DIR="$T"
printf 'END\n' > "$T/list"
"$WINE" explorer /desktop=shell,4480x1440 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 4
cd "$WINEPREFIX/drive_c"
probe() { "$WINE" probe.exe "$@" 2>/dev/null | tr -d '\r'; }
# the DPI of the monitor at X (screen) in "list" output
mondpi() { echo "$2" | awk -v x="$1" '$1 == "MON" && $3 <= x && x < $5 {print $7; exit}'; }

W=$(probe)
echo "$W" | sed 's/^/      /'
hits=$(echo "$W" | awk '$1 == "HITS" {print $2}'); misses=$(echo "$W" | awk '$1 == "HITS" {print $4}')
echo "$W" | grep -qx 'FROMPOINT second' && pass "MonitorFromPoint of a point on the 1080p monitor is that monitor" \
    || fail "MonitorFromPoint(2700,100) is not the 1080p monitor"
echo "$W" | awk '$1 == "WINDOW" { exit !($2 >= 2500 && $4 <= 4500) }' && pass "a window there maximizes on the 1080p monitor ($(echo "$W" | grep '^WINDOW'))" \
    || fail "the window maximized elsewhere: $(echo "$W" | grep '^WINDOW')"
[ -n "$hits" ] && [ "$hits" -gt 20 ] && [ "$misses" = 0 ] && pass "every point of a per-monitor aware window on the 1080p monitor finds it ($hits points)" \
    || fail "WindowFromPoint over the window on the 1080p monitor: $hits found it, $misses did not"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
