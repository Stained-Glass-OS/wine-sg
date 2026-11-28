#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# An elevated program's broadcasts reach the person's desktop, one way (patches/sg/8150).
#
# On Windows an elevated program shares the person's desktop: its HWND_BROADCAST (setx /M,
# an installer's WM_SETTINGCHANGE "Environment", WM_FONTCHANGE after a font install) reaches the
# shell and every program there, and UIPI only stops messages from below. Here an elevated
# program runs on a Wine desktop of its own, WinSta0\sg-elevated-<display> (sg-elevated-run), and
# its broadcasts stayed there (console1 2026-11-28: elevated setx /M never reached explorer).
#
# Listeners on the shell's desktop, on sg-elevated-9, on another elevated desktop sg-elevated-8
# and on a desktop named Winlogon; a broadcaster on sg-elevated-9, then one on the shell's desktop.
# The elevated one must reach the shell's, both elevated ones, and not Winlogon; the shell's must
# stay on the shell's desktop. Mutant: SG_MUTANT_ELEVATED_BROADCAST_STAYS (win32u).
#
#   WINE=/opt/wine-sg/bin/wine test/elevbcast-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null || { echo "SKIP: needs xvfb-run"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-elevbcast.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/elevbcast-probe.exe" "$HERE/elevbcast-probe.c" -luser32 \
    || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/elevbcast-probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 800x600 /f >/dev/null 2>&1
"$WINESERVER" -w

C="$WINEPREFIX/drive_c"
cat > "$T/session.sh" <<EOF2
#!/bin/sh
cd "$C"
up() { i=0; while [ \$i -lt 60 ] && [ ! -s "$C/elevbcast-\$1.up" ]; do sleep 0.5; i=\$((i + 1)); done; }
"$WINE" explorer /desktop=shell,800x600 > /dev/null 2>&1 &
sleep 5
"$WINE" elevbcast-probe.exe listen user 40 > /dev/null 2>&1 &
"$WINE" elevbcast-probe.exe on sg-elevated-9 listen elev 40 > /dev/null 2>&1 &
"$WINE" elevbcast-probe.exe on sg-elevated-8 listen other 40 > /dev/null 2>&1 &
"$WINE" elevbcast-probe.exe on Winlogon listen winlogon 40 > /dev/null 2>&1 &
for n in user elev other winlogon; do up \$n; done
sleep 2
"$WINE" elevbcast-probe.exe on sg-elevated-9 send FromElevated 5a5a > "$T/send-elev.out" 2>&1
sleep 2
"$WINE" elevbcast-probe.exe send FromShell 1111 > "$T/send-shell.out" 2>&1
sleep 3
EOF2
chmod +x "$T/session.sh"
timeout -s KILL 240 xvfb-run -a -s "-screen 0 800x600x24" "$T/session.sh" > "$T/session.out" 2>&1
l() { tr -d '\r' < "$C/elevbcast-$1.log" 2>/dev/null; }
for n in user elev other winlogon; do echo "      $n: $(l $n | tr '\n' ' ')"; done
for n in user elev other winlogon; do [ -s "$C/elevbcast-$n.up" ] || fail "listener $n did not start: $(l $n)"; done
l elev | grep -qx 'setting FromElevated' && pass "the elevated program's own desktop hears its broadcast" \
    || fail "the elevated program's own desktop did not hear it"
l user | grep -qx 'setting FromElevated' && pass "the person's desktop hears an elevated program's WM_SETTINGCHANGE (sent)" \
    || fail "the elevated program's WM_SETTINGCHANGE did not reach the person's desktop"
l user | grep -qx 'font 5a5a' && pass "and its posted WM_FONTCHANGE" \
    || fail "the elevated program's posted WM_FONTCHANGE did not reach the person's desktop"
l other | grep -qx 'setting FromElevated' && pass "another elevated program's desktop hears it (one desktop on Windows)" \
    || fail "another elevated desktop did not hear it"
l winlogon | grep -q 'FromElevated\|font 5a5a' && fail "a Winlogon desktop heard the elevated broadcast" \
    || pass "a desktop no program shares (Winlogon) does not hear it"
l user | grep -qx 'setting FromShell' && pass "the shell's own broadcast reaches its desktop" \
    || fail "the shell's own broadcast did not reach its desktop"
if l elev | grep -q 'FromShell\|font 1111' || l other | grep -q 'FromShell\|font 1111'; then
    fail "a broadcast from the person's desktop reached an elevated program (one way only)"
else
    pass "a broadcast from the person's desktop does not reach the elevated programs"
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
