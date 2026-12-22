#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A console program never starts the GPU drivers and prints nothing it did not write (patches/sg/win32u/8492,
# main's decision 2026-12-22). Wine 12 lists every GPU through EGL as well as Vulkan when a process writes the
# display record (upstream df47c58019); on a host whose EGL fails (here: Xvfb, no DRI) Mesa printed
# "libEGL warning: egl: failed to create dri2 screen" twice into every console tool's stderr, and each started
# the GPU drivers (~25 llvmpipe threads) to print one line.
#  - a console program writing the record (no desktop running): no libEGL / libvulkan in its maps, stderr empty
#  - a GUI program after it lists the GPUs (the record says the console one did not): the adapter is the one a
#    GUI program alone sees; its stderr is empty too (Mesa logs only fatal errors: EGL_LOG_LEVEL)
#  - a console program reading that record sees the same adapter, still without the drivers
#  - a console program that asks about adapters (D3DKMTEnumAdapters2) gets them, and the GUI's adapter name
#   WINE=/opt/wine-sg/bin/wine test/consolegpu-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${CONSOLEGPU_DPY:-641}"
while [ -e "/tmp/.X${DPY}-lock" ] || [ -e "/tmp/.X11-unix/X${DPY}" ]; do DPY=$((DPY + 1)); done
XP=""
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

for need in Xvfb xdpyinfo "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-consolegpu.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix"
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

TMPDIR=/var/tmp "$MINGW" -O2 -mconsole -o "$T/cons.exe" "$HERE/consolegpu-probe.c" 2>"$T/cc.err" &&
TMPDIR=/var/tmp "$MINGW" -O2 -mwindows -o "$T/gui.exe" "$HERE/consolegpu-probe.c" 2>>"$T/cc.err" ||
    { cat "$T/cc.err"; echo "FAIL  the probe did not build"; echo "RESULT: FAIL"; exit 1; }

Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
mkdir -p "$T/prefix"
export WINEPREFIX="$T/prefix" WINEDEBUG=${GATE_DEBUG:--all} WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset WAYLAND_DISPLAY; export DISPLAY=":$DPY"
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w 2>/dev/null

fails=0
chk() { if [ "$2" = 0 ]; then printf 'PASS  %s\n' "$1"; else printf 'FAIL  %s\n' "$1"; fails=$((fails + 1)); fi; }
# run NAME EXE ARGS: a file, not a pipe (a crashed probe leaves helpers holding it)
run() {
    n=$1; shift
    (cd "$T" && timeout -s KILL 120 "$WINE" "$@" >"$T/$n.raw" 2>"$T/$n.err" </dev/null)
    tr -d '\r' <"$T/$n.raw" >"$T/$n.out"
    sed 's/^/    /' "$T/$n.out"
}
val() { sed -n "s/^$2=//p" "$T/$1.out" | head -1; }
noerr() { # the program's stderr: nothing (Xvfb's "X connection ... broken" at the server's end aside)
    grep -v '^X connection to' "$T/$1.err" | grep -q . && { sed 's/^/    stderr: /' "$T/$1.err" | head -5; return 1; }
    return 0
}
fresh() { "$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w 2>/dev/null; "$WINESERVER" -p; }

# EGL_LOG_LEVEL=warning: Mesa prints its warnings for whoever asks -- the way to see which process ran EGL
# (EGL fails on Xvfb: no DRI). Plain runs show what a program prints by itself.
# A console program's first window-station call starts the desktop (explorer), and the desktop's owner writes
# the record; a console program writes it itself when the record is another X server's (8923's
# SG_DISPLAY_SERVER mark) -- the case a console tool meets after a lock screen's.
warn() { EGL_LOG_LEVEL=warning run "$@"; }
egl() { grep -q '^libEGL' "$T/$1.err"; }

# the reference: a GUI program that writes the record (first in a fresh server)
fresh; warn ref "$T/gui.exe" show
REF=$(val ref adapter)
[ -n "$REF" ]; chk "a GUI program sees a display adapter: $REF" $?
EGLREF=0; egl ref && EGLREF=1
[ $EGLREF = 1 ] || echo "NOTE  this Wine lists no GPU through EGL here (or EGL works): the EGL rows prove little"

# a console program in a fresh server: the desktop it starts lists the GPUs, with nothing in the program's stderr
fresh; run c0 "$T/cons.exe" show
[ "$(val c0 screen)" = 1024x768 ]; chk "console program: the screen ($(val c0 screen))" $?
[ "$(val c0 adapter)" = "$REF" ]; chk "... the adapter ($(val c0 adapter))" $?
noerr c0; chk "... its stderr is empty (Mesa's warnings in the desktop it started are not the program's)" $?

# a console program that writes the record itself lists no GPUs
SG_DISPLAY_SERVER=gate1 warn c1 "$T/cons.exe" show
[ "$(val c1 screen)" = 1024x768 ]; chk "console program writing the record: the screen ($(val c1 screen))" $?
noerr c1; chk "... no EGL ran (stderr empty even with EGL_LOG_LEVEL=warning)" $?
[ "$(val c1 vulkan)" = 0 ]; chk "... no Vulkan loader (vulkan=$(val c1 vulkan))" $?
# a GUI program reading that record lists them and writes it again
SG_DISPLAY_SERVER=gate1 warn g1 "$T/gui.exe" show
[ "$(val g1 adapter)" = "$REF" ]; chk "a GUI program after it: the adapter ($(val g1 adapter))" $?
if [ $EGLREF = 1 ]; then egl g1; chk "... it listed the GPUs (EGL ran): the console program's record listed none" $?; fi
SG_DISPLAY_SERVER=gate1 warn c2 "$T/cons.exe" show
[ "$(val c2 adapter)" = "$REF" ]; chk "a console program reading the GUI's record: $(val c2 adapter)" $?
noerr c2; chk "... no EGL ran" $?

# a console program that asks about adapters lists them
fresh; run k0 "$T/cons.exe" show
SG_DISPLAY_SERVER=gate2 warn k1 "$T/cons.exe" kmt
n=$(sed -n 's/^kmt=0 count=//p' "$T/k1.out")
[ "${n:-0}" -ge 1 ]; chk "console program: D3DKMTEnumAdapters2 lists adapters ($(sed -n 's/^kmt=//p' "$T/k1.out"))" $?
[ "$(val k1 adapter-after)" = "$REF" ]; chk "... the adapter: $(val k1 adapter-after)" $?
if [ $EGLREF = 1 ]; then egl k1; chk "... it listed the GPUs when it asked (EGL ran)" $?; fi

if [ $fails = 0 ]; then echo "RESULT: PASS"; exit 0; fi
echo "RESULT: FAIL"; exit 1
