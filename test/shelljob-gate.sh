#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The desktop's shell is in no program's job (patches/sg/8100; test/shelljob-probe.c), 64- and
# 32-bit. Godot's *_console.exe wrapper waits on its kill-on-close job's completion port for
# JOB_OBJECT_MSG_ACTIVE_PROCESS_ZERO; when the game started the desktop's explorer.exe, explorer
# joined the game's job, the job never emptied and the wrapper hung after the game quit.
# Mutant: SG_MUTANT_SHELL_IN_JOB (server/process.c).
#   WINE=/opt/wine-sg/bin/wine test/shelljob-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"; export WINESERVER
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
sg_gate_display || exit $?
T=$(mktemp -d /var/tmp/sg-shelljob.XXXXXX)
P=shelljob-probe
export WINEPREFIX="$T/prefix" WINEDEBUG=${GATE_DEBUG:--all} WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/$P.exe" "$HERE/$P.c" 2>"$T/cc.log" ||
    { cat "$T/cc.log"; echo "FAIL  the probe did not build"; echo "RESULT: FAIL"; exit 1; }
command -v i686-w64-mingw32-gcc >/dev/null &&
    TMPDIR=/var/tmp i686-w64-mingw32-gcc -O1 -o "$T/${P}32.exe" "$HERE/$P.c" 2>>"$T/cc.log"
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
rc=0
for p in $P ${P}32; do
    [ -f "$T/$p.exe" ] || continue
    echo "== $p"
    # each run starts with no desktop shell: the probe's child must be the one that starts it
    "$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w
    (cd "$T" && timeout -s KILL 150 "$WINE" "$T/$p.exe" </dev/null 2>/dev/null) | tr -d '\r' > "$T/$p.out"
    cat "$T/$p.out"
    grep -qx 'RESULT: PASS' "$T/$p.out" || rc=1
done
[ $rc = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $rc
