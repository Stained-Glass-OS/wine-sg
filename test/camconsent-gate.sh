#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Settings > Privacy > Camera off keeps programs from the camera (patch 8503).
#
# The capability access ConsentStore "webcam" Value Deny (desktop apps, HKCU
# ...\NonPackaged; apps, HKCU; the device, HKLM) was honoured by nothing: Media
# Foundation's and DirectShow's video capture still opened the camera. As
# Windows refuses a blocked desktop app, opening a camera now fails with
# E_ACCESSDENIED, before any device is touched.
#
# test/camconsent-probe.c opens a camera that is not there (a made-up symbolic
# link, DirectShow index 99 -- never a real webcam) through MFCreateDeviceSource
# and the VFW capture filter's IPersistPropertyBag::Load:
#   - allowed: neither is refused with E_ACCESSDENIED (they fail: no such camera)
#   - desktop apps denied, the device denied: both E_ACCESSDENIED (0x80070005)
# Mutant: mf and qcap built with -DSG_MUTANT_CAMERA_DENY_IGNORED fail it.
#
#   WINE=/opt/wine-sg/bin/wine test/camconsent-gate.sh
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
T=$(mktemp -d /var/tmp/sg-camconsent.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM

"$MINGW" -O2 -o "$T/camconsent-probe.exe" "$HERE/camconsent-probe.c" -lmfplat -lmf -lmfuuid -lole32 -loleaut32 -luuid -lstrmiids \
    || { fail "probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
probe() { timeout -s KILL 120 "$WINE" "$T/camconsent-probe.exe" 2>/dev/null | tr -d '\r'; }
reg() { timeout -s KILL 60 "$WINE" reg "$@" >/dev/null 2>&1; }
CS='Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\webcam'
both_denied() { [ "$1" = "MF 80070005 DSHOW 80070005" ]; }

out=$(probe); echo "      allowed: $out"
case "$out" in MF*DSHOW*) ;; *) fail "the probe did not run: $out"; exit 1 ;; esac
echo "$out" | grep -q 80070005 && fail "allowed: a camera open was refused for privacy ($out)" \
    || pass "allowed: opening a camera is not refused for privacy (no such camera: $out)"
reg add "HKCU\\$CS\\NonPackaged" /v Value /d Deny /f
out=$(probe); echo "      desktop apps denied: $out"
both_denied "$out" && pass "Settings > Privacy > Camera off for desktop apps: Media Foundation and DirectShow refuse (E_ACCESSDENIED)" \
    || fail "desktop apps denied: $out"
reg add "HKCU\\$CS\\NonPackaged" /v Value /d Allow /f
reg add "HKLM\\$CS" /v Value /d Deny /f
out=$(probe); echo "      device denied: $out"
both_denied "$out" && pass "the device's camera access off: refused" || fail "device denied: $out"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
