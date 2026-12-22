#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The consent prompt comes up on the requesting window's display (wine-sg 8941, ledger i1631), as
# Windows' does: shell32's SgElevate relay tells sg-elevate where the window that asked is --
# --window "X Y", its centre in ten-thousandths of the virtual screen -- when sg-elevate.features
# lists "window". On a 1600x600 Wine desktop (Xvfb) the probe puts a window of its own in the
# foreground and starts the relay; the stand-in sg-elevate records its arguments.
#   1. a window at 1000,100 400x200 (centre 1200,200): --window "7500 3333"
#   2. a window at 100,300 300x200 (centre 250,400): --window "1562 6666"
#   3. a window over the whole screen (the shell's desktop is one): no --window (the main display)
#   4. an sg-elevate without "window" in its features: no --window (an older sg-session)
# Mutant SG_MUTANT_ELEVATE_NO_WINDOW (dlls/shell32/shlexec.c) fails 1 and 2.
#   WINE=/opt/wine-sg/bin/wine test/elevwindow-gate.sh   (sockets: run inside netns-run.sh / unshare -rn)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW missing"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: Xvfb missing"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-elevwindow.XXXXXX); XP=
export WINEPREFIX="$T/prefix" WINEDEBUG=${GATE_DEBUG:--all} WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset WAYLAND_DISPLAY
# shellcheck disable=SC2317  # invoked via trap
cleanup() { "$WINESERVER" -k 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT
trap 'exit 1' INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/probe.exe" "$HERE/elevwindow-probe.c" -luser32 -lgdi32 2>"$T/cc.log" ||
    { cat "$T/cc.log"; echo "FAIL  probe did not build"; exit 1; }
# the stand-in broker client: records its arguments, answers --ready, runs nothing
cat > "$T/elevate" <<EOS
#!/bin/sh
ready=""
printf '%s|' "\$@" > "$T/argv.new"; echo >> "$T/argv.new"; mv "$T/argv.new" "$T/argv"
while :; do case "\$1" in --ready) ready=\$2; shift 2 ;; --code|--window) shift 2 ;; *) break ;; esac; done
[ -n "\$ready" ] && printf 0 > "\$ready"
exit 0
EOS
chmod 755 "$T/elevate"
printf 'ready\ncode\nwindow\n' > "$T/features"
printf 'ready\ncode\n' > "$T/features-old"
Xvfb -displayfd 3 -screen 0 1600x600x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
[ -s "$T/display" ] || { echo "FAIL  Xvfb did not start"; exit 1; }
export DISPLAY=":$(cat "$T/display")"
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d Default /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v Default /d 1600x600 /f >/dev/null 2>&1
"$WINESERVER" -w
# run FEATURES X Y W H: what the relay passed for a window there
run() {
    rm -f "$T/argv"
    SG_ELEVATE="$T/elevate" SG_ELEVATE_FEATURES="$T/$1" timeout -s KILL 120 "$WINE" "$T/probe.exe" "$2" "$3" "$4" "$5" \
        2>/dev/null </dev/null | tr -d '\r' > "$T/probe.out"
    got=$(cat "$T/argv" 2>/dev/null)
}
run features 1000 100 400 200
case "$got" in
*'|--window|7500 3333|--wine|'*) pass "a window at 1000,100 400x200: --window \"7500 3333\"" ;;
*) fail "window at 1000,100: '$got' ($(tr '\n' ' ' < "$T/probe.out"))" ;;
esac
run features 100 300 300 200
case "$got" in
*'|--window|1562 6666|--wine|'*) pass "a window at 100,300 300x200: --window \"1562 6666\"" ;;
*) fail "window at 100,300: '$got' ($(tr '\n' ' ' < "$T/probe.out"))" ;;
esac
run features 0 0 1600 600
case "$got" in
'') fail "whole-screen window: the relay did not run ($(tr '\n' ' ' < "$T/probe.out"))" ;;
*--window*) fail "a window over the whole screen gave a place: '$got'" ;;
*) pass "a window over the whole screen: no --window (the main display)" ;;
esac
run features-old 1000 100 400 200
case "$got" in
'') fail "older sg-elevate: the relay did not run ($(tr '\n' ' ' < "$T/probe.out"))" ;;
*--window*) fail "an sg-elevate without \"window\" got it: '$got'" ;;
*) pass "an sg-elevate without \"window\" in its features: no --window" ;;
esac
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
