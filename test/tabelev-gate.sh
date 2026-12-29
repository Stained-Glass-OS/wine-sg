#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Alt+Tab's order with an administrator program's window (GitHub #36), as on Windows: the window used last is the
# second one, whichever desktop it is on. An elevated program's window is on the Wine desktop
# WinSta0\sg-elevated-<display>, so that the Z order says nothing about it and the session's; the switcher listed them
# last, and with two session windows open Alt+Tab did not go back to the administrator's.
# A stand-in sg-lockctl (SG_LOCKCTL) serves the compositor's list of them, which the gate writes; the two desktops
# share one X server. The keys coming from the elevated display are fgelev-vm.py's.
#   WINE=/opt/wine-sg/bin/wine test/tabelev-gate.sh
# Mutants (explorer): SG_MUTANT_TAB_ELEVATED_LAST, SG_MUTANT_TAB_ELEVATED_SECOND, SG_MUTANT_TAB_LEFT_UNSEEN,
# SG_MUTANT_TAB_STALE, SG_MUTANT_TAB_IGNORES_LIST, SG_MUTANT_TAB_SWITCHER_COUNTS
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null && command -v cc >/dev/null || { echo "SKIP: needs $MINGW and cc"; exit 77; }
command -v xvfb-run >/dev/null && command -v xdotool >/dev/null || { echo "SKIP: needs xvfb-run and xdotool"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-tabelev.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER T WINE
trap '"$WINESERVER" -k 2>/dev/null; [ -n "${KEEP:-}" ] && echo "kept $T" || rm -rf "$T"' EXIT INT TERM
cc -O2 -o "$T/fake-lockctl" "$HERE/fake-lockctl.c" || { echo "FAIL  stand-in did not build"; exit 1; }
"$MINGW" -municode -O2 -o "$T/tabelev-probe.exe" "$HERE/tabelev-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
"$MINGW" -municode -O2 -o "$T/taskbar-probe.exe" "$HERE/taskbar-probe.c" -lshell32 -lgdi32 -luser32 || { echo "FAIL  taskbar probe did not build"; exit 1; }
# notes each time the taskbar asks for the elevated windows: it has read the answer before by then
printf '#!/bin/sh\n"%s/fake-lockctl" "$@"; r=$?\n[ "$1" = WINDOWS ] && echo x >> "%s/asked"\nexit $r\n' "$T" "$T" > "$T/lockctl"; chmod +x "$T/lockctl"; : > "$T/asked"
cp "$T/tabelev-probe.exe" "$T/taskbar-probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
echo END > "$T/list"
cat > "$T/session.sh" <<'EOF'
#!/bin/sh
rc=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; rc=1; }
cd "$WINEPREFIX/drive_c" || exit 1
mkdir -p "$T/run"
export SG_LOCK_CONTROL=/nonexistent SG_LOCKCTL="$T/lockctl" SG_FAKE_DIR="$T" XDG_RUNTIME_DIR="$T/run"
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 120 ]; do sleep 0.5; i=$((i + 1)); done
sleep 4
win() { "$WINE" tabelev-probe.exe "$1" "$2" "$3" > "$T/$1.out" 2>/dev/null & sleep 3; }
win A 420 60; win B 720 60; win elevated 60 400
X=$(sed -n 's/^xwin=//p' "$T/elevated.out" | tr -d '\r')
[ -n "$X" ] || { fail "the elevated probe did not start: $(cat "$T/elevated.out")"; exit 1; }
list() { echo "3 $X 60 400 260 160 shown $1 elevated" > "$T/windows.new"; mv "$T/windows.new" "$T/windows"; }   # the compositor's
n() { grep -c '^front' "$T/$1.out"; }
mark() { a=$(n A) b=$(n B) e=$(n elevated); }
# which windows came in front since
came() { sleep 1; echo "$([ "$(n A)" = "$a" ] || printf A)$([ "$(n B)" = "$b" ] || printf B)$([ "$(n elevated)" = "$e" ] || printf E)"; }
up() { xdotool search --name 'shell - Wine Desktop' windowraise 2>/dev/null; sleep 0.3; }
clickA() { up; xdotool mousemove 550 150 click 1; sleep 0.7; }
clickB() { up; xdotool mousemove 850 150 click 1; sleep 0.7; }
tab() { xdotool keydown alt; sleep 0.2; for k in $(seq "$1"); do xdotool key Tab; sleep 0.2; done; xdotool keyup alt; }
list -; clickB; clickA; mark
case "$(n A)$(n B)" in 0*|*0) fail "the session's windows do not come in front (A $(n A), B $(n B))"; exit 1 ;; esac
tab 1; o=$(came); [ "$o" = B ] && pass "an administrator window never used is not the second one" || fail "before the elevated window is used, Alt+Tab goes to [$o], not B"
clickA; list focused; sleep 3; list -; clickA; sleep 3; mark
tab 1; o=$(came); [ "$o" = E ] && pass "from a session window back to the administrator's used before it, with another session window open" || fail "Alt+Tab goes to [$o], not to the elevated window"
list focused; sleep 3.5; list -; clickA; sleep 3; clickB; mark
tab 1; o=$(came); [ "$o" = A ] && pass "two session windows used since: to the other one" || fail "Alt+Tab goes to [$o], not A"
mark; tab 2; o=$(came); [ "$o" = E ] && pass "and the administrator's is the third" || fail "Alt+Tab+Tab goes to [$o], not to the elevated window"
# at once, the compositor's list a second or two behind: from the elevated window to A, and back (the click only gives
# the session's X window the keys; the list still says that the elevated one is in front)
list focused; sleep 5; clickB; clickA; tab 1; sleep 0.5; mark; tab 1; o=$(came)
[ "$o" = E ] && pass "there and back again at once, before the compositor's list says so" || fail "Alt+Tab twice from the elevated window: [$o]"
# Alt held: the switcher has the keyboard, and the compositor's list says that the elevated window has not. That is nobody
# going to the session's window under it: from there on to the third window, the elevated one is the last used
list -; clickB; clickA; list focused; sleep 5; clickB; clickA; mark
xdotool keydown alt key Tab; sleep 0.3; list -; sleep 4; xdotool key Tab; sleep 0.3; xdotool keyup alt; o=$(came); mark; tab 1; o="$o$(came)"
[ "$o" = BE ] && pass "from it to the third window, Alt held for seconds: it is the last one used still" || fail "Alt held, Tab twice, and Alt+Tab: [$o], not [BE]"
# the elevated window comes in front by itself just after Alt+Tab between two of the session's: seen as at any time, so
# that the first click on its button minimizes it
asked() { k=$(($(wc -l < "$T/asked") + $1)); i=0; while [ "$(wc -l < "$T/asked")" -lt $k ] && [ $i -lt 100 ]; do sleep 0.05; i=$((i + 1)); done; }
bar=$("$WINE" taskbar-probe.exe state 2>/dev/null | tr -d '\r' | sed -n 's/^button=//p' | tail -1)   # the last one is its
clickA; list -; sleep 4; clickB; asked 1
tab 1; list focused; asked 2; sleep 0.3; up
m=$(grep -c '^minimized' "$T/elevated.out"); xdotool mousemove $(echo "$bar" | awk -F, '{ printf "%d %d", ($1 + $3) / 2, ($2 + $4) / 2 }') click 1; sleep 1.5
[ "$(grep -c '^minimized' "$T/elevated.out")" -gt "$m" ] && pass "in front by itself just after an Alt+Tab, a click on its button minimizes it" \
    || fail "a click on the button [$bar] of the elevated window in front did not minimize it: $(tail -2 "$T/elevated.out" | tr '\r\n' '  ')"
exit $rc
EOF
timeout -s KILL 300 xvfb-run -a -s '-screen 0 1024x700x24' sh "$T/session.sh" && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
