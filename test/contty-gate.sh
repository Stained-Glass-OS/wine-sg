#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A shell in a pseudo console started by a graphical program (Terminal, VS Code) uses the console, not the program's
# own standard handles (8991, ledger i1860), as on Wine 10: a program of the Linux session has /dev/null as its input and
# the session's log as its output, where one on Windows has nothing. The shell read the end of /dev/null and Terminal's
# tab closed as it opened.
#   WINE=/opt/wine-sg/bin/wine test/contty-gate.sh      Mutant: SG_MUTANT_CONPTY_PARENT_HANDLES (kernelbase/process.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-contty.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
RC=0
x86_64-w64-mingw32-gcc -mwindows -O2 -w -o "$T/contty-probe.exe" "$HERE/contty-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
cp "$T/contty-probe.exe" "$WINEPREFIX/drive_c/"
row() { tr -d '\r' < "$WINEPREFIX/drive_c/contty.log" > "$T/log" 2>/dev/null
    for k in "shown:the shell's output is in the console" "typed:what is typed there reaches it" "runs:it goes on running"; do
        if grep -qx "${k%%:*}=1" "$T/log"; then echo "PASS  $1: ${k#*:}"; else echo "FAIL  $1: ${k#*:} ($(tr '\n' ' ' < "$T/log"))"; RC=1; fi; done; rm -f "$WINEPREFIX/drive_c/contty.log"; }
timeout -s KILL 60 "$WINE" 'C:\contty-probe.exe' </dev/null >/dev/null 2>&1; row "/dev/null for input and output"
timeout -s KILL 60 "$WINE" 'C:\contty-probe.exe' </dev/null >"$T/session.log" 2>&1; row "a log file for output"
grep -q "from-cmd" "$T/session.log" && { echo "FAIL  the shell wrote to the session's log"; RC=1; } || echo "PASS  nothing of the shell's in the log"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
