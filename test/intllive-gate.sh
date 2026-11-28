#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A program already running follows a change to the user's formats (patch 8500).
#
# Wine read each override in Control Panel\International (sShortDate,
# sShortTime ...) once per process and kept it: a format changed in Settings >
# Region > Change data formats, intl.cpl or another program's SetLocaleInfo
# reached only programs started after it -- the taskbar clock kept the old
# format until the next sign-in. On Windows running programs see the change at
# once. kernelbase now watches the key and reads the overrides again when it
# changes.
#
# The probe reads its formats, then another process (reg add, as Settings
# writes them) changes sShortDate and sShortTime; the probe must see both,
# and format a date with the new short date, within a second.
#
#   WINE=/opt/wine-sg/bin/wine test/intllive-gate.sh
#   SG_MUTANT_INTL_CACHED_FOREVER in kernelbase/locale.c (the old caching) fails it.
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
T=$(mktemp -d /var/tmp/sg-intllive.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM

"$MINGW" -O2 -municode -mconsole -o "$T/intllive-probe.exe" "$HERE/intllive-probe.c" || { fail "probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
intl='HKCU\Control Panel\International'
ready=$(timeout 60 "$WINE" winepath -w "$T/ready" 2>/dev/null | tr -d '\r')

timeout -s KILL 60 "$WINE" "$T/intllive-probe.exe" "$ready" > "$T/out" 2>/dev/null &
P=$!
i=0; while [ ! -e "$T/ready" ] && [ $i -lt 300 ]; do sleep 0.1; i=$((i + 1)); done
[ -e "$T/ready" ] || { fail "the probe did not start: $(cat "$T/out")"; exit 1; }
sleep 0.5
timeout -s KILL 60 "$WINE" reg add "$intl" /v sShortTime /d HH:mm /f >/dev/null 2>&1
timeout -s KILL 60 "$WINE" reg add "$intl" /v sShortDate /d yyyy-MM-dd /f >/dev/null 2>&1
wait $P
out=$(tr -d '\r' < "$T/out" | paste -sd' ')
echo "      $out"
case "$out" in
"BEFORE M/d/yyyy h:mm tt 9/25/2026 AFTER yyyy-MM-dd HH:mm 2026-09-25 "*)
    pass "a running program sees the new short date and time, and formats dates with them" ;;
"BEFORE M/d/yyyy"*"UNCHANGED"*)
    fail "the running program kept the formats it read first (the change reached only new programs): $out" ;;
*)  fail "unexpected: $out" ;;
esac
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
