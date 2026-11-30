#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# UI ribbon framework object model and image factory (patch 3579); the markup
# is a resource of type UIFILE, as the Ribbon compiler names it (patch 9303;
# mutant SG_MUTANT_RIBBON_WRONG_TYPE, uiribbon/uiribbon.c).
# 9309: while the markup is not drawn the framework is not offered, as on a system
# without the Windows Ribbon: CoCreateInstance gives REGDB_E_CLASSNOTREG in a new
# prefix; a prefix still holding the old registration gets CLASS_E_CLASSNOTAVAILABLE
# and loses the key on its next update (wine.inf); the image factory stays. A build
# that offers it (mutant SG_MUTANT_RIBBON_AVAILABLE, uiribbon/main.c) fails here; with
# that build, SG_RIBBON_OBJECTMODEL=1 checks the object model (through the old key).
#
#   WINE=/opt/wine-sg/bin/wine test/fastb-ribbon-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
#   SG_XVFB_N=260 to name the display
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null || { echo "SKIP: needs xvfb-run"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-fastb-ribbon.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
mkdir -p "$T/inc"
BUILD=$(dirname "$WINE")
[ -f "$BUILD/include/uiribbon.h" ] || { echo "SKIP: needs $BUILD/include/uiribbon.h"; exit 77; }
cp "$BUILD/include/uiribbon.h" "$T/inc/"
printf 'ribbon markup stand-in' > "$T/dummy.bin"
echo 'APPLICATION_RIBBON UIFILE "dummy.bin"' > "$T/res.rc"
(cd "$T" && x86_64-w64-mingw32-windres res.rc res.o) || { echo "FAIL  windres"; exit 1; }
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/probe.exe" "$HERE/fastb-ribbon-probe.c" -I"$T/inc" "$T/res.o" -lole32 -loleaut32 -luuid -luser32 -lgdi32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
cat > "$T/run.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
timeout -s KILL 180 "$WINE" probe.exe \$1 2>/dev/null </dev/null | tr -d '\r' > "$T/probe.out"
EOS
chmod +x "$T/run.sh"
XN=${SG_XVFB_N:+-n $SG_XVFB_N}
[ -n "$XN" ] || XN=-a
probe() { timeout -s KILL 300 xvfb-run $XN -s '-screen 0 1024x768x24' "$T/run.sh" "$@"; cat "$T/probe.out"; }
CLS='HKLM\Software\Classes\CLSID\{926749FA-2615-4987-8845-C33E65F2B957}'
oldreg() {
    "$WINE" reg add "$CLS\InprocServer32" /ve /d 'C:\windows\system32\uiribbon.dll' /f >/dev/null 2>&1
    "$WINE" reg add "$CLS\InprocServer32" /v ThreadingModel /d Apartment /f >/dev/null 2>&1
    "$WINESERVER" -w
}
if [ "${SG_RIBBON_OBJECTMODEL:-}" = 1 ]; then
    oldreg
    probe objectmodel
    grep -qx 'RESULT: PASS' "$T/probe.out" && exit 0
    exit 1
fi
RC=0
probe
grep -qx 'RESULT: PASS' "$T/probe.out" || RC=1
grep -qx 'FRAMEWORK 0x80040154' "$T/probe.out" && echo "PASS  the ribbon framework is not registered (REGDB_E_CLASSNOTREG): programs fall back to menus" ||
    { echo "FAIL  the ribbon framework is offered or fails otherwise: $(grep FRAMEWORK "$T/probe.out")"; RC=1; }
# a prefix made before 9309 still has the framework's class key
oldreg
probe
grep -qx 'FRAMEWORK 0x80040111' "$T/probe.out" && echo "PASS  ...nor offered through an old prefix's registration (CLASS_E_CLASSNOTAVAILABLE)" ||
    { echo "FAIL  old registration: $(grep FRAMEWORK "$T/probe.out")"; RC=1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -u >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" reg query "$CLS" >/dev/null 2>&1 && { echo "FAIL  the prefix update left the framework's old class key"; RC=1; } ||
    echo "PASS  the prefix update takes the old class key away (wine.inf)"
[ $RC = 0 ] && echo "GATE PASS" || echo "GATE FAIL"
exit $RC
