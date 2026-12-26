#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The pointer's device changes (a second mouse, a pen, a mouse plugged in, the first movement after the sign-in): every
# thread with a window reads the new device's buttons, on Wine's one shared X connection. One thread closed the
# device while another still asked about it: BadDevice, and Xlib's handler ended the program -- the shell too, at the
# sign-in ("shell exited abnormally") (1000, winex11). Twenty-four threads with windows, six times 1500 changes; four more
# make windows and size them: a lock over that connection had them wait for each other for good of device.
#   WINE=/opt/wine-sg/bin/wine test/devswitch-gate.sh   (needs libxi-dev, libxtst-dev)
# Mutants: SG_MUTANT_MAPPING_UNLOCKED (set in both winex11.drv/mouse.c and x11drv_main.c), SG_MUTANT_LOCK_SHARED_CONNECTION (x11drv_main.c, 8971).
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for t in xvfb-run cc "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-devswitch.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
cc -O2 -o "$T/helper" "$HERE/devswitch-xhelper.c" -lX11 -lXi -lXtst 2>/dev/null || { echo "SKIP: the X helper did not build (libxi-dev, libxtst-dev)"; exit 77; }
"$MINGW" -O2 -o "$T/p.exe" "$HERE/devswitch-probe.c" -lgdi32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
cat > "$T/session.sh" <<EOF2
for k in 1 2 3 4 5 6; do
"$WINE" "$T/p.exe" > "$T/out\$k" 2> "$T/err\$k" &
i=0; while ! grep -q ready "$T/out\$k" && [ \$i -lt 60 ]; do sleep 0.5; i=\$((i + 1)); done
sleep 1; "$T/helper" 1500 > "$T/helper.out" 2>&1; wait \$!
done
EOF2
timeout -s KILL 330 xvfb-run -a -s "-screen 0 800x600x24" sh "$T/session.sh"
if ! grep -q '^moved' "$T/helper.out"; then echo "SKIP: $(tail -1 "$T/helper.out")"; exit 77; fi
for k in 1 2 3 4 5 6; do
o=$(tr -d '\r' < "$T/out$k" | tail -1)
case "$o" in "alive moves=0 "*) fail "$k: the pointer never reached the program" ;;
    alive*) pass "$k: the program lives through 1500 changes of the pointer's device ($o)" ;;
    frozen*) fail "$k: threads wait for each other for good ($o)" ;;
    *) fail "$k: the program ended: $(grep -v '^$' "$T/err$k" | tail -4 | tr '\n' ' ')" ;; esac
done
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
