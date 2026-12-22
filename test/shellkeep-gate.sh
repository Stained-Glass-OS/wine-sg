#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8884 (GitHub #38): in the shell's desktop every program's X
# windows are inside the shell's desktop X window, and died with it when the
# shell ended (crashed, or ended from Task Manager): the next X request on one
# got BadWindow and Xlib's handler ended the program -- Discord and ShareX
# vanished, tray icons and all, at a shell restart. On Windows only the shell
# ends. Under Xvfb: the shell, a probe with a window; the shell is killed; the
# probe, not having read its messages yet, hides and shows its window (as
# Discord did); then the shell starts again.
#  - the probe must still run after touching its dead window;
#  - its window must be shown again, in the new shell's desktop.
#   WINE=... test/shellkeep-gate.sh
#  - the restarted taskbar must list it (a button), as Windows' does at its start.
# Mutants: SG_MUTANT_X_GONE_FATAL (dlls/winex11.drv/x11drv_main.c),
#          SG_MUTANT_NO_DESKTOP_REMADE, SG_MUTANT_REMADE_NOT_REDRAWN (dlls/winex11.drv/window.c),
#          SG_MUTANT_NO_RUNNING_BUTTONS (programs/explorer/systray.c).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
DPY=${DPY:-$((700 + $$ % 200))}
W=$(mktemp -d /var/tmp/sg-shellkeep.XXXXXX)
: > "$W/out"
fails=0 XP= EP= PP=
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
for t in Xvfb xdpyinfo xwininfo xwd python3 "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
cleanup() { set +e; [ -n "$PP" ] && kill "$PP" 2>/dev/null; [ -n "$EP" ] && kill "$EP" 2>/dev/null; WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; [ -n "$XP" ] && kill "$XP"; sleep 1; rm -rf "$W" "/tmp/.X${DPY}-lock"; }
trap cleanup EXIT
TMPDIR=/var/tmp "$MINGW" -O2 -o "$W/probe.exe" "$HERE/shellkeep-probe.c" -luser32 -lgdi32 || { fail "probe did not build"; exit 1; }
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY" WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 & EP=$!
sleep 8
WINEDEBUG=${SG_PROBE_DEBUG:--all} "$WINE" "$W/probe.exe" 'Z:'"$(printf '%s' "$W/go" | tr / '\\')" > "$W/out" 2>"$W/err" & PP=$!
# the probe's X window: viewable (it and every X window above it mapped)
shown() { local id; id=$(xwininfo -root -tree 2>/dev/null | sed -n 's/^ *\(0x[0-9a-f]*\) "sgkeep-probe".*/\1/p' | head -1)
          [ -n "$id" ] && xwininfo -id "$id" 2>/dev/null | grep -q 'Map State: IsViewable'; }
# ... and drawn: the screen's pixel in the middle of it is the probe's red
red() { local id x y w h; id=$(xwininfo -root -tree 2>/dev/null | sed -n 's/^ *\(0x[0-9a-f]*\) "sgkeep-probe".*/\1/p' | head -1)
        [ -n "$id" ] || return 1
        eval "$(xwininfo -id "$id" | sed -n 's/^ *Absolute upper-left X: *\(-*[0-9]*\)/x=\1/p; s/^ *Absolute upper-left Y: *\(-*[0-9]*\)/y=\1/p; s/^ *Width: *\([0-9]*\)/w=\1/p; s/^ *Height: *\([0-9]*\)/h=\1/p')"
        xwd -root -silent | python3 -c '
import struct, sys
d = sys.stdin.buffer.read(); f = struct.unpack(">25I", d[:100])
hs, order, bpp, bpl, nc = f[0], f[7], f[11], f[12], f[19]
x, y = int(sys.argv[1]), int(sys.argv[2]); o = hs + nc * 12 + y * bpl + x * (bpp // 8)
p = int.from_bytes(d[o:o + 4], "little" if order == 0 else "big")
sys.exit(0 if (p >> 16) & 255 > 200 and (p >> 8) & 255 < 60 and p & 255 < 60 else 1)' $((x + w / 2)) $((y + h * 2 / 3)); }
i=0; while ! grep -q '^UP' "$W/out" && [ $i -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
grep -q '^UP' "$W/out" && shown && red && pass "the probe's window is on the screen, drawn" \
    || { fail "the probe's window did not come up: $(tr '\n' ' ' < "$W/out")"; exit 1; }
grep -q '^BUTTON 1' "$W/out" && pass "...with its taskbar button" || fail "the probe has no taskbar button at first: $(tr '\n' ' ' < "$W/out")"
# the shell ends -- only this gate's: the machine's and the person's explorer.exe look the same to pgrep
pid=
for p in $(pgrep -u "$(id -u)" -f '^C:.windows.system32.explorer.exe /desktop'); do
    tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | grep -qx "WINEPREFIX=$W/prefix" && { pid=$p; break; }
done
[ -n "$pid" ] || { fail "the gate's shell process was not found"; exit 1; }
kill -9 "$pid"
wait "$EP" 2>/dev/null
sleep 2
touch "$W/go"
sleep 4
grep -q '^TOUCHED' "$W/out" && kill -0 "$PP" 2>/dev/null && pass "the program still runs after touching its window that died with the shell" \
    || fail "the program ended when it touched its window after the shell ended: $(tr '\n' ' ' < "$W/out")"
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 & EP=$!
i=0; while ! shown && [ $i -lt 30 ]; do sleep 0.5; i=$((i + 1)); done
sleep 1
kill -0 "$PP" 2>/dev/null && shown && pass "its window is shown again in the restarted shell's desktop" \
    || fail "its window is not back on the screen after the shell started again"
i=0; while ! red && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
red && pass "...and drawn again (its surface is in the new window)" \
    || { fail "its window is back but not drawn"; [ -n "${SG_GATE_KEEP:-}" ] && { xwd -root -silent > "$SG_GATE_KEEP/shellkeep.xwd"; cp "$W/err" "$W/out" "$SG_GATE_KEEP/"; }; }
[ "$fails" = 0 ] || { echo "--- probe stderr:"; grep -v "^[0-9a-f]*:fixme" "$W/err" | tail -n 15; }
# the restarted shell's taskbar lists the programs already running (8885)
i=0; while [ "$(sed -n 's/^BUTTON //p' "$W/out" | tr -d '\r' | tail -1)" != 1 ] && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
sed -n '/^TOUCHED/,$p' "$W/out" | grep -q '^BUTTON 0' && [ "$(sed -n 's/^BUTTON //p' "$W/out" | tr -d '\r' | tail -1)" = 1 ] \
    && pass "the restarted shell's taskbar has its button again" \
    || fail "no taskbar button for it in the restarted shell: $(tr '\n' ' ' < "$W/out")"
echo "shellkeep-gate: $fails failure(s)"
[ "$fails" = 0 ]
