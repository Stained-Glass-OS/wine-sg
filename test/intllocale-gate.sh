#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A program already running follows another regional format (patch 8655), as
# a Windows program sees Settings > Region's "Regional format" change: its user
# locale (GetUserDefaultLocaleName, GetUserDefaultLCID) and the month and day
# names it formats dates with. Before, only the overrides followed (8500); the
# locale stayed the one the program started with.
#
# The probe reads its locale (en-US, "September"); another process changes
# LocaleName to fr-FR as Settings writes it; the probe must see fr-FR,
# "septembre" and LCID 040c within 15 s.
#
#   WINE=/opt/wine-sg/bin/wine test/intllocale-gate.sh
#   SG_MUTANT_INTL_LOCALE_KEPT in kernelbase/locale.c fails it.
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
T=$(mktemp -d /var/tmp/sg-intllocale.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM

"$MINGW" -O2 -municode -mconsole -o "$T/intllocale-probe.exe" "$HERE/intllocale-probe.c" || { fail "probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
intl='HKCU\Control Panel\International'
ready=$(timeout 60 "$WINE" winepath -w "$T/ready" 2>/dev/null | tr -d '\r')

timeout -s KILL 60 "$WINE" "$T/intllocale-probe.exe" "$ready" > "$T/out" 2>/dev/null &
P=$!
i=0; while [ ! -e "$T/ready" ] && [ $i -lt 300 ]; do sleep 0.1; i=$((i + 1)); done
[ -e "$T/ready" ] || { fail "the probe did not start: $(cat "$T/out")"; exit 1; }
sleep 0.5
timeout -s KILL 60 "$WINE" reg add "$intl" /v LocaleName /d fr-FR /f >/dev/null 2>&1
wait $P
out=$(tr -d '\r' < "$T/out" | paste -sd' ')
echo "      $out"
case "$out" in
"BEFORE en-US September AFTER fr-FR septembre 040c"*)
    pass "a running program follows another regional format: fr-FR, its month names (septembre), its LCID" ;;
"BEFORE en-US"*"UNCHANGED"*)
    fail "the running program kept its first locale (only new programs saw the change): $out" ;;
*)  fail "unexpected: $out" ;;
esac
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
