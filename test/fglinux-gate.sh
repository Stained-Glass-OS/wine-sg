#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A Linux program started from a program the person works in comes to the front (8958, ledger i1870): its window comes up
# in a frame of the shell's, and the shell gets the starter's right for it -- once, and only until the person
# goes on in another program. Firefox opened from the Store stayed behind it, with its button flashing. One that nobody clicked for stays
# behind, as the foreground lock (9930) has it, and so does one an administrator's program starts in the session.
#   WINE=/opt/wine-sg/bin/wine test/fglinux-gate.sh      Mutants: SG_MUTANT_FG_LINUX_NO_GRANT, SG_MUTANT_FG_LINUX_GRANT_ELEVATED (server/queue.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
unset SESSION_MANAGER WAYLAND_DISPLAY
for t in Xvfb xwininfo xdotool cc "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-fglinux.XXXXXX); XP=; AP=; XB=
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; [ -n "$AP" ] && kill "$AP" 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null; [ -n "$XB" ] && kill "$XB" 2>/dev/null; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
RC=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; RC=1; }
cc -O2 -o "$T/fake-lockctl" "$HERE/fake-lockctl.c" || { echo "FAIL  stand-in did not build"; exit 1; }
cc -O2 -o "$T/app" "$HERE/embedlock-app.c" -lX11 || { echo "FAIL  embedlock-app did not build"; exit 1; }
"$MINGW" -O2 -o "$T/probe.exe" "$HERE/fglinux-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x700x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Control Panel\Desktop' /v ForegroundLockTimeout /t REG_DWORD /d 200000 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
printf 'END\n' > "$T/list"
mkdir -p "$T/run"
export SG_LOCK_CONTROL=/nonexistent SG_LOCKCTL="$T/fake-lockctl" SG_FAKE_DIR="$T" XDG_RUNTIME_DIR="$T/run"
WINEDEBUG="${EMBED_DEBUG:--all}" "$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
i=0; while ! xwininfo -root -children 2>/dev/null | grep -q '"shell - Wine Desktop"' && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 4
cd "$WINEPREFIX/drive_c"
printf '#!/bin/sh\nexec "%s" 60 "%s"\n' "$T/app" "$T/app.log" > "$T/launch"; chmod +x "$T/launch"
"$WINE" probe.exe "$T/launch" > "$T/p" 2>/dev/null &
i=0; while ! grep -q up "$T/p" && [ $i -lt 120 ]; do sleep 0.5; i=$((i + 1)); done; sleep 1
last() { tr -d '\r' < "$T/p" | grep "^$1" | tail -1; }
is() { [ "$2" = "$3" ] && pass "$1" || fail "$1: '$2', want '$3'"; }
click() { xdotool mousemove "$1" 100; sleep 0.3; xdotool click 1; sleep 0.7; }
framed() {   # the Linux program's window as the compositor lists it; then who is in front
    i=0; while ! grep -q '^A ' "$T/app.log" 2>/dev/null && [ $i -lt 80 ]; do sleep 0.1; i=$((i + 1)); done
    printf '%d shown - lockA\tlockA\nEND\n' "$(awk '$1 == "A" {print $2}' "$T/app.log")" > "$T/list"
    i=0; while ! xwininfo -root -tree | grep -q '"lockA"' && [ $i -lt 40 ]; do sleep 0.25; i=$((i + 1)); done; sleep 4
}
gone() { pkill -P $$ -f "$T/app" 2>/dev/null; for p in $(pgrep -f "^$T/app"); do kill "$p"; done; printf 'END\n' > "$T/list"; sleep 3; rm -f "$T/app.log"; : > "$T/app.log"; }
: > "$T/app.log"
click 850; is "a click that starts nothing" "$(last click)" "click started=0"
"$T/launch" & framed
is "a Linux program nobody clicked for stays behind" "$(last front)" "front fgapp"; gone
click 650; is "a click that starts a Linux program" "$(last click)" "click started=1"; framed
is "its window comes to the front" "$(last front)" "front SgLinuxWindow"; gone
"$WINE" probe.exe /bin/true other > "$T/p2" 2>/dev/null &
i=0; while ! grep -q up "$T/p2" && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done; sleep 1
click 850; click 650; xdotool mousemove 850 400; sleep 0.2; xdotool click 1; sleep 0.3; xdotool type z; sleep 0.5
is "started, and gone on in another program" "$(tr -d '\r' < "$T/p2" | grep key)" "key"; framed
is "its window stays behind the one worked in" "$(last front)" "front fgother"; gone
# an administrator's program (a desktop and a display of its own) that starts a Linux one in the session: nothing of the
# session's comes before it on its account
Xvfb -displayfd 3 -screen 0 1024x700x24 -nolisten tcp 3>"$T/displayb" >/dev/null 2>&1 & XB=$!
i=0; while [ ! -s "$T/displayb" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done; B=":$(cat "$T/displayb")"
printf '#!/bin/sh\nexport DISPLAY=%s\nexec "%s" 60 "%s"\n' "$DISPLAY" "$T/app" "$T/app.log" > "$T/launchb"; chmod +x "$T/launchb"
click 850; b4=$(last front)
DISPLAY="$B" SG_WINSTATION="WinSta0\\sg-elevated-7" "$WINE" probe.exe "$T/launchb" > "$T/pe" 2>/dev/null &
i=0; while ! grep -q up "$T/pe" && [ $i -lt 120 ]; do sleep 0.5; i=$((i + 1)); done; sleep 2
DISPLAY="$B" xdotool mousemove 650 100; sleep 0.3; DISPLAY="$B" xdotool click 1; sleep 0.7
is "an administrator's program starts a Linux one" "$(tr -d '\r' < "$T/pe" | grep '^click' | tail -1)" "click started=1"; framed
is "its window in the session stays behind (before: $b4)" "$(last front)" "$b4"; gone; kill "$XB" 2>/dev/null
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
