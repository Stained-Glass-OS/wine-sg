#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Programs that start by themselves after a sign-in, before the person touches anything, come to the front as they start (8972,
# with 9930). The first window that came to the front was taken for the person's input, and the foreground lock kept every
# later one behind for 200 s. Once the person has typed into one, the next that starts by itself stays behind. On a shell
# desktop; the X keyboard and mouse (xdotool) are the person's.
#   WINE=/opt/wine-sg/bin/wine test/fgfirst-gate.sh   (WINESERVER=... for a build tree; ARTIFACTS=DIR)
# Mutant: SG_MUTANT_FG_FIRST_WINDOW_IS_INPUT (server/queue.c).
set -u
unset DISPLAY XAUTHORITY
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for t in Xvfb xdotool "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done

T=$(mktemp -d /var/tmp/sg-fgfirst.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree,mshtml=" WINESERVER
XP=
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    [ -n "${ARTIFACTS:-}" ] && mkdir -p "$ARTIFACTS" && cp "$T"/*.out "$T"/*.png "$ARTIFACTS"/ 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
"$MINGW" -O2 -o "$T/fglock-probe.exe" "$HERE/fglock-probe.c" -lgdi32 || { fail "probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x800 /f >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/fglock-probe.exe" "$WINEPREFIX/drive_c/"
cd "$WINEPREFIX/drive_c" || exit 1
"$WINE" explorer /desktop=shell,1280x800 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3

P() { "$WINE" fglock-probe.exe "$@" 2>/dev/null | tr -d '\r'; }
W() { "$WINE" fglock-probe.exe win "$@" >/dev/null 2>&1 & sleep 3; }
Q() { q=$(P query "$@"); echo "query: $q" >> "$T/log.out"; }

W FgA 100 80; Q FgA
case "$q" in "fg=FgA"*) pass "nobody has touched anything: the first program that starts is in front ($q)" ;; *) fail "the first program: $q" ;; esac
W FgB 400 150; Q FgA FgB
case "$q" in "fg=FgB"*) pass "a second one that starts by itself comes to the front ($q)" ;; *) fail "a second program, nobody having touched anything: $q (want fg=FgB)" ;; esac
W FgC 640 420; Q FgB FgC
case "$q" in "fg=FgC"*) pass "and a third ($q)" ;; *) fail "a third program: $q (want fg=FgC)" ;; esac
xdotool type --delay 40 abc; sleep 0.8
W FgD 60 420; Q FgC FgD
case "$q" in "fg=FgC | FgC text=abc"*) pass "once the person types into one, the next that starts by itself stays behind ($q)" ;; *) fail "after typing: $q (want fg=FgC with abc)" ;; esac
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
