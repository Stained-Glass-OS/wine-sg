#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Focus assist (patches/sg/9024, ledger i0758). Settings > System > Notifications & actions wrote
# FocusAssist (HKCU\Software\Stained Glass\Notifications: 0 off, 1 priority only, 2 alarms only) and
# nothing read it: every toast still showed. Now, as on Windows, a toast focus assist holds back is not
# shown but is in the notification centre all the same and counted (FocusHeld) for the summary
# afterwards; priority only lets through alarms, reminders and calls and the programs on the priority
# list (PriorityApps); alarms only lets through alarms; a program's balloon is held back by either.
# Under Xvfb, the shell's taskbar; test/focusassist-probe.c.
#   WINE=/opt/wine-sg/bin/wine test/focusassist-gate.sh
# Mutant: windows.ui and explorer built with -DSG_MUTANT_FOCUS_IGNORED.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-focusassist.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -municode -o "$T/fa.exe" "$HERE/focusassist-probe.c" \
    -lole32 -loleaut32 -lruntimeobject -luser32 -lshell32 -luuid || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
cp "$T/fa.exe" "$WINEPREFIX/drive_c/fa.exe"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 &
sleep 8
K='HKCU\Software\Stained Glass\Notifications'
level() { "$WINE" reg add "$K" /v FocusAssist /t REG_DWORD /d "$1" /f >/dev/null 2>&1; }
toast() { timeout -s KILL 60 "$WINE" 'C:\fa.exe' "$@" 2>/dev/null | tr -d '\r'; }
held() { "$WINE" reg query "$K" /v FocusHeld 2>/dev/null | tr -d '\r' | awk '/FocusHeld/ { print $3 }'; }
inhist() { "$WINE" reg query "$K\\History" /s 2>/dev/null | tr -d '\r' | grep -q "Title.*REG_SZ.*$1"; }
expect() {  # expect WANT LABEL probe-args...
    want=$1 label=$2; shift 2
    out=$(toast "$@")
    case "$out" in *"=$want"*) pass "$label" ;; *) fail "$label: $out" ;; esac
}

expect 1 "focus assist off: a toast shows" SG.Probe.A none "Off toast"
level 1
expect 0 "priority only: an ordinary toast is held back" SG.Probe.A none "Held toast"
inhist "Held toast" && pass "...it is in the notification centre all the same" || fail "held toast not in the history"
expect 1 "priority only: a reminder shows" SG.Probe.A reminder "Reminder toast"
expect 1 "priority only: an alarm shows" SG.Probe.A alarm "Alarm toast 1"
"$WINE" reg add "$K\\PriorityApps" /v SG.Probe.P /t REG_DWORD /d 1 /f >/dev/null 2>&1
expect 1 "priority only: a program on the priority list shows" SG.Probe.P none "Priority toast"
expect 0 "priority only: a balloon is held back" balloon "Held balloon"
level 2
expect 0 "alarms only: a reminder is held back" SG.Probe.A reminder "Held reminder"
expect 0 "alarms only: even a priority program" SG.Probe.P none "Held priority"
expect 1 "alarms only: an alarm shows" SG.Probe.A alarm "Alarm toast 2"
h=$(held)
[ "$h" = 0x4 ] && pass "the held-back ones are counted for the summary (FocusHeld $h)" || fail "FocusHeld '$h' (want 0x4)"
level 0
expect 1 "off again: toasts show" SG.Probe.A none "Back toast"
expect 1 "...and balloons" balloon "Back balloon"
exit $RC
