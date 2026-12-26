#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# SetFocus in a program the foreground lock keeps behind (8969, with 9930): it gets the focus in its own thread, as on
# Windows and Wine 10 (Paint.NET opens the files it is given only then), and nothing else: the person's window keeps the
# foreground and every key typed, also while the other one calls SetFocus over and over. A click still brings it
# forward, with the keys. With the X keyboard and mouse (xdotool) as the person, on a shell desktop.
#   WINE=/opt/wine-sg/bin/wine test/fgsetfocus-gate.sh   (WINESERVER=... for a build tree; ARTIFACTS=DIR)
# Mutant: SG_MUTANT_SETFOCUS_NEEDS_FOREGROUND (dlls/win32u/input.c).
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

T=$(mktemp -d /var/tmp/sg-fgsetfocus.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree,mshtml=" WINESERVER
XP=
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    [ -n "${ARTIFACTS:-}" ] && mkdir -p "$ARTIFACTS" && cp "$T"/*.out "$T"/*.png "$ARTIFACTS"/ 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
"$MINGW" -O2 -o "$T/fglock-probe.exe" "$HERE/fglock-probe.c" -lgdi32 && "$MINGW" -O2 -o "$T/fgsetfocus-probe.exe" "$HERE/fgsetfocus-probe.c" || { fail "probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x800 /f >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/fglock-probe.exe" "$T/fgsetfocus-probe.exe" "$WINEPREFIX/drive_c/"
cd "$WINEPREFIX/drive_c" || exit 1
"$WINE" explorer /desktop=shell,1280x800 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3

P() { "$WINE" fglock-probe.exe "$@" 2>/dev/null | tr -d '\r'; }
W() { "$WINE" fglock-probe.exe win "$@" >/dev/null 2>&1 & sleep 3; }
Q() { q=$(P query "$@"); echo "query: $q" >> "$T/log.out"; }
click() { xdotool mousemove "$1" "$2" click 1; sleep 1; }
L() { grep "^$1 " "$T/s.out" 2>/dev/null; }

W FgA 100 80
click 310 230; xdotool type --delay 40 abc; sleep 0.8; Q FgA
case "$q" in "fg=FgA | FgA text=abc"*) ;; *) fail "FgA, clicked and typed into: $q"; exit 1 ;; esac
: > "$T/s.raw"; "$WINE" fgsetfocus-probe.exe > "$T/s.raw" 2>/dev/null & PP=$!
s() { tr -d '\r' < "$T/s.raw" > "$T/s.out" 2>/dev/null; }
i=0; while s; ! L later >/dev/null && [ $i -lt 60 ]; do sleep 0.25; i=$((i + 1)); done
case "$(L shown)" in *"foreground=other"*) ;; *) fail "the program was not kept behind: $(L shown)" ;; esac
case "$(L setfocus)" in *"active=me focus=child foreground=other"*) pass "SetFocus in a program kept behind gives it its focus ($(L setfocus))" ;; *) fail "SetFocus while kept behind: $(L setfocus)" ;; esac
case "$(L later)" in *"active=me focus=child foreground=other"*) pass "and it keeps it, still behind" ;; *) fail "half a second later: $(L later)" ;; esac
xdotool type --delay 120 defghijklm
i=0; while s; ! grep -q ready "$T/s.out" && [ $i -lt 60 ]; do sleep 0.25; i=$((i + 1)); done
Q FgA
case "$q" in "fg=FgA | FgA text=abcdefghijklm active=1"*) pass "what the person types while it asks over and over stays theirs ($q)" ;; *) fail "typing while the program calls SetFocus: $q" ;; esac
case "$(L typed)" in *"foreground=other text=.") pass "none of the keys reached it ($(L typed))" ;; *) fail "the program kept behind has: $(L typed)" ;; esac
click 900 560; xdotool type --delay 40 xyz; wait $PP; s; Q FgA
case "$(L end)" in *"foreground=me text=xyz.") pass "a click brings it forward, with the keys ($(L end))" ;; *) fail "clicked and typed into: $(L end)" ;; esac
case "$q" in *"FgA text=abcdefghijklm "*) ;; *) fail "FgA after the other was clicked: $q" ;; esac
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
