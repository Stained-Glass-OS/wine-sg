#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Settings > Multitasking's virtual desktop lists reach the taskbar and Alt+Tab (patch 8501).
#
# "On the taskbar, show windows that are open on" and "Pressing Alt+Tab shows
# windows that are open on" (Windows' VirtualDesktopTaskbarFilter and
# VirtualDesktopAltTabFilter in Explorer\Advanced: 1 only the desktop in use,
# the default; 0 all desktops) were written by Settings and read by nothing.
# Alpha on desktop 1, Beta on desktop 2, desktop 1 in use:
#   - by default the taskbar has Alpha's button only, and Alt+Tab leaves Alpha in front
#   - VirtualDesktopTaskbarFilter 0 (announced "TraySettings", as Settings does):
#     both buttons
#   - VirtualDesktopAltTabFilter 0: Alt+Tab offers Beta, and choosing it goes to
#     desktop 2 with Beta in front
# Mutant: explorer built with -DSG_MUTANT_VD_FILTERS_IGNORED fails it.
#
#   WINE=/opt/wine-sg/bin/wine test/vdfilter-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }

command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null && command -v xdotool >/dev/null || { echo "SKIP: needs xvfb-run and xdotool"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-vdfilter.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM

"$MINGW" -O2 -o "$T/vdesk-probe.exe" "$HERE/vdesk-probe.c" -ldwmapi -lgdi32 -lole32 || { fail "probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/vdesk-probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VirtualDesktops' /v VirtualDesktopIDs \
    /t REG_BINARY /d 5347564431000000a1b2c3d4e5f60718 /f >/dev/null 2>&1
"$WINESERVER" -w
ADV='HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'

cat > "$T/session.sh" <<EOF2
#!/bin/sh
cd "$WINEPREFIX/drive_c"
P() { echo "\$*" >> "$T/log.out"; "$WINE" vdesk-probe.exe "\$@" 2>/dev/null | tr -d '\r' >> "$T/log.out"; }
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
i=0; while ! "$WINE" vdesk-probe.exe query 2>/dev/null | grep -q desktops= && [ \$i -lt 60 ]; do sleep 1; i=\$((i + 1)); done
sleep 2
"$WINE" vdesk-probe.exe window Alpha 60 60 >/dev/null 2>&1 &
sleep 3
P new; sleep 1; P switch 1; sleep 2
"$WINE" vdesk-probe.exe window Beta 520 200 >/dev/null 2>&1 &
sleep 3
P switch 0; sleep 2
echo "== default" >> "$T/log.out"
P query; P taskbar
xdotool keydown alt key Tab; sleep 0.8; xdotool keyup alt; sleep 1.5
P foreground; P query
echo "== taskbar all" >> "$T/log.out"
"$WINE" reg add '$ADV' /v VirtualDesktopTaskbarFilter /t REG_DWORD /d 0 /f >/dev/null 2>&1
P settingchange TraySettings; sleep 2
P taskbar
echo "== alttab all" >> "$T/log.out"
"$WINE" reg add '$ADV' /v VirtualDesktopAltTabFilter /t REG_DWORD /d 0 /f >/dev/null 2>&1
P settingchange TraySettings; sleep 1
xdotool keydown alt key Tab; sleep 0.8; xdotool keyup alt; sleep 2
P foreground; P query
EOF2
chmod +x "$T/session.sh"
timeout -s KILL 240 xvfb-run -a -s "-screen 0 1024x700x24" sh "$T/session.sh" >/dev/null 2>&1
log=$(cat "$T/log.out" 2>/dev/null)
sec() { echo "$log" | sed -n "/^== $1\$/,/^== /p"; }
d=$(sec default); t=$(sec 'taskbar all'); a=$(sec 'alttab all')
echo "$d" | grep -q 'current=0' && echo "$d" | grep -q '^buttons=1$' && pass "by default the taskbar has only the desktop in use's button (Alpha)" \
    || fail "default taskbar: $(echo "$d" | tr '\n' ' ')"
echo "$d" | sed -n '/^foreground/,$p' | grep -q 'Alpha' && pass "by default Alt+Tab offers nothing from the other desktop (Alpha stays in front)" \
    || fail "default Alt+Tab: $(echo "$d" | tr '\n' ' ')"
echo "$t" | grep -q '^buttons=2$' && pass "taskbar filter 0 (all desktops): Alpha's and Beta's buttons" \
    || fail "taskbar all desktops: $(echo "$t" | tr '\n' ' ')"
echo "$a" | grep -q 'Beta' && echo "$a" | grep -q 'current=1' && pass "Alt+Tab filter 0: Beta is offered, and choosing it goes to its desktop" \
    || fail "Alt+Tab all desktops: $(echo "$a" | tr '\n' ' ')"
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || { echo "$log" | sed 's/^/      /'; echo "RESULT: FAIL"; }
exit "$RC"
