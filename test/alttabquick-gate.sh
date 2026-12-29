#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A short Alt+Tab while a program is busy (ledger i1876). The switcher takes the windows' pictures before it has its
# keyboard hook; a program slow to draw kept it past Alt's release, which nobody noted then: it stayed open for a second,
# and another Alt+Tab within it was one Tab more, to the third window.
#   - Alt+Tab, and again 0.8 s later: there and back
#   - Alt held: the switcher stays, and the next Tab goes on in it
#   WINE=/opt/wine-sg/bin/wine test/alttabquick-gate.sh
# Mutant (explorer/vdesktop.c): SG_MUTANT_ALTTAB_RELEASE_LOST
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: needs $MINGW"; exit 77; }
command -v xvfb-run >/dev/null && command -v xdotool >/dev/null || { echo "SKIP: needs xvfb-run and xdotool"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-alttabquick.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER T WINE
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -municode -O2 -o "$T/tabelev-probe.exe" "$HERE/tabelev-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/tabelev-probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
cat > "$T/session.sh" <<'EOF'
#!/bin/sh
rc=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; rc=1; }
cd "$WINEPREFIX/drive_c" || exit 1
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 120 ]; do sleep 0.5; i=$((i + 1)); done
sleep 4
win() { "$WINE" tabelev-probe.exe "$@" > "$T/$1.out" 2>/dev/null & sleep 3; }
win Slow 60 400 500; win B 720 60; win A 420 60
n() { grep -c '^front' "$T/$1.out"; }
mark() { a=$(n A) b=$(n B) s=$(n Slow); }
came() { echo "$([ "$(n A)" = "$a" ] || printf A)$([ "$(n B)" = "$b" ] || printf B)$([ "$(n Slow)" = "$s" ] || printf Slow)"; }
start() { xdotool mousemove 850 150 click 1; sleep 1; xdotool mousemove 550 150 click 1; sleep 1; mark; }
tab() { xdotool keydown alt key Tab keyup alt; }
start; [ "$(n A)" -gt 0 ] && [ "$(n B)" -gt 0 ] || { fail "the windows do not come in front (A $(n A), B $(n B))"; exit 1; }
bad=""
for i in 1 2 3 4; do start; tab; sleep 0.8; o=$(came); mark; tab; sleep 2; o="$o $(came)"; [ "$o" = "B A" ] || bad="$bad [$o]"; done
[ -z "$bad" ] && pass "Alt+Tab and Alt+Tab again 0.8 s later go there and back beside a busy program, four times" || fail "Alt+Tab twice, 0.8 s apart:$bad, not [B A]"
start; xdotool keydown alt key Tab; sleep 2.5; o=$(came); xdotool key Tab; sleep 0.5; xdotool keyup alt; sleep 2; o="$o/$(came)"
[ "$o" = /Slow ] && pass "with Alt held the switcher stays, and Tab goes on to the third window" || fail "Alt held: [$o], not [/Slow]"
exit $rc
EOF
timeout -s KILL 300 xvfb-run -a -s '-screen 0 1024x700x24' sh "$T/session.sh" && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
