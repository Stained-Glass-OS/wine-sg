#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# DirectInput 7 and older list a HID stick with a simulation rudder as DIDEVTYPEJOYSTICK_RUDDER, as on Windows
# (patches/sg/input/2875; on Wine 12 the enumeration answers from a cache made at version 8, which lost the
# rudder). A HID stick with a rudder made through /dev/uhid (test/dinput-uhid-rudder.py), read by winebus's
# hidraw backend (its own report descriptor, as a USB stick), under Xvfb; SKIP (77) without a writable
# /dev/uhid.
#
#   WINE=/opt/wine-sg/bin/wine test/dinputrudder-gate.sh
# Mutant: dinput -DSG_MUTANT_DIT_RUDDER_CACHE (the cache's rudder bit unused) -> FAIL.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null || { echo "SKIP: needs xvfb-run"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
[ -w /dev/uhid ] || { echo "SKIP: /dev/uhid is not writable"; exit 77; }
T=$(mktemp -d /var/tmp/sg-dinputrudder.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
STICK=
cleanup() {
    [ -n "$STICK" ] && kill "$STICK" 2>/dev/null
    "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$WINEPREFIX" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/dinputrudder-probe.exe" "$HERE/dinputrudder-probe.c" -ldinput8 -ldxguid -lole32 -luuid \
    || { echo "FAIL  probe did not build"; exit 1; }
# the stick must exist before wineboot starts the bus
python3 "$HERE/dinput-uhid-rudder.py" > "$T/stick.out" 2>&1 &
STICK=$!
i=0
until grep -q created "$T/stick.out" 2>/dev/null; do
    i=$((i + 1)); [ $i -gt 40 ] && { echo "SKIP: could not create the uhid stick"; exit 77; }
    python3 -c 'import time; time.sleep(0.25)'
done
python3 -c 'import time; time.sleep(1)'
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
# the stick through winebus's hidraw backend (its own HID descriptor): with SDL and evdev on, winebus takes
# a stick it does not know through them, and both report it as a gamepad with generic axes (upstream's
# design; a real stick with a rudder Wine knows -- Thrustmaster, VKB, ... -- goes through hidraw)
"$WINE" reg add 'HKLM\System\CurrentControlSet\Services\winebus' /v 'Enable SDL' /t REG_DWORD /d 0 /f >/dev/null 2>&1
"$WINE" reg add 'HKLM\System\CurrentControlSet\Services\winebus' /v DisableInput /t REG_DWORD /d 1 /f >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/dinputrudder-probe.exe" "$WINEPREFIX/drive_c/"
cat > "$T/run.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
timeout -s KILL 180 "$WINE" dinputrudder-probe.exe 2>/dev/null </dev/null | sed -u 's/\r\$//' > "$T/probe.out"
EOS
chmod +x "$T/run.sh"
timeout -s KILL 300 xvfb-run -a -s '-screen 0 1024x768x24' "$T/run.sh"
cat "$T/probe.out"
grep -q '^SKIP' "$T/probe.out" && exit 77
grep -qx 'RESULT: PASS' "$T/probe.out" && exit 0
exit 1
