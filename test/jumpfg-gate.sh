#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A document chosen in a taskbar button's Jump List comes to the front (ledger i1844): shell32 opens it from a thread of
# the shell's, and the program it starts there has the right the person's click gave (the foreground lock, wine-sg 9930,
# 8972). On the shell's desktop, with test/jumpfg-probe.c and test/fglock-probe.c:
#   - the person types in FgA, opens the list of JumpMain with the right button and chooses a document: its window, which
#     comes two seconds later, is in front
#   - the same when they type in FgA again while it starts: it stays behind, as any program would
# Mutant: SG_MUTANT_FG_NO_LOCK (server/queue.c) for the second. (The first has the right twice, by inheritance and as a
# descendant of the program clicked last: no single mutant takes it.)
#   WINE=/opt/wine-sg/bin/wine test/jumpfg-gate.sh   (WINESERVER=... for a build tree)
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

T=$(mktemp -d /var/tmp/sg-jumpfg.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree,mshtml=" WINESERVER
XP=
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    [ -n "${ARTIFACTS:-}" ] && mkdir -p "$ARTIFACTS" && cp "$T"/*.out "$T"/*.png "$ARTIFACTS"/ 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
"$MINGW" -municode -O2 -o "$T/jumpfg-probe.exe" "$HERE/jumpfg-probe.c" -lole32 -lshell32 || { fail "probe did not build"; exit 1; }
"$MINGW" -O2 -o "$T/fglock-probe.exe" "$HERE/fglock-probe.c" -lgdi32 || { fail "probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x800 /f >/dev/null 2>&1
"$WINESERVER" -w
U=$(ls "$WINEPREFIX/drive_c/users" | grep -v -e '^Public$' | head -1)
DESK=$("$WINE" winepath -u "C:\\users\\$U\\Desktop" 2>/dev/null | tr -d '\r')
sg_prefix_safe "$WINEPREFIX" || exit 1
r=$(realpath -m "$DESK")
case "$r" in "$T"/*|"$SG_GATE_HOME"/*) ;; *) echo "FAIL  the Desktop is outside the gate's folders: $DESK"; exit 1 ;; esac
mkdir -p "$DESK"
echo one > "$DESK/alpha.txt"
echo two > "$DESK/bravo.txt"
echo three > "$DESK/bistro.txt"
cp "$T/fglock-probe.exe" "$T/jumpfg-probe.exe" "$WINEPREFIX/drive_c/"; mkdir -p "$WINEPREFIX/drive_c/t"; for f in first second; do echo x > "$WINEPREFIX/drive_c/t/$f.jfg"; done
cd "$WINEPREFIX/drive_c" || exit 1
"$WINE" explorer /desktop=shell,1280x800 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3

P() { "$WINE" fglock-probe.exe "$@" 2>/dev/null | tr -d '\r'; }
Q() { q=$(P query "$@"); echo "query: $q" >> "$T/log.out"; }
click() { xdotool mousemove "$1" "$2" click 1; sleep 1; }

"$WINE" fglock-probe.exe win FgA 500 120 >/dev/null 2>&1 &
"$WINE" jumpfg-probe.exe >/dev/null 2>&1 &
sleep 4
# choose N times down in JumpMain's list
choose() {
    set -- "$1" $(P button JumpMain); xdotool mousemove $(($2 + $4 / 2)) $(($3 + $5 / 2)) click 3; sleep 1.5
    n=$1; while [ "$n" -gt 0 ]; do xdotool key Down; sleep 0.2; n=$((n - 1)); done; xdotool key Return; }
click 700 280; xdotool type --delay 40 abc; sleep 0.8; Q FgA
case "$q" in "fg=FgA | FgA text=abc"*) ;; *) fail "FgA, clicked and typed into: $q" ;; esac
choose 2; sleep 4; o=$(P find second.jfg)
[ "$o" = "1 fg=1" ] && pass "a document chosen in the Jump List comes in front" || fail "second.jfg: $o ($(P zorder | tr '\n' ' '))"
click 700 280; choose 3; sleep 0.8; click 700 280; xdotool type --delay 40 def; sleep 4; o=$(P find first.jfg); Q FgA
[ "$o" = 1 ] || [ "$o" = "1 fg=0" ] && case "$q" in "fg=FgA | FgA text=abcdef"*) true ;; *) false ;; esac \
    && pass "not when the person went on typing elsewhere" || fail "first.jfg: $o, $q"
exit $RC
