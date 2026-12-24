#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A CD drive is opened by the program that uses it, with its own rights (patches/sg/drivers/9973): Wine 12's CD
# driver opened it itself, as the Windows system's account, which has no rights on the drive (error 5 for the
# signed-in person) -- and had it had any, everyone would have had them. The driver takes only the very drive,
# really opened. 64- and 32-bit. The drive is a file (test/cdowner-shim.c, LD_PRELOAD): no CD drive is needed or
# touched. With a real drive, discs and two people: test/cddrive-gate.sh (QA VM).
#   WINE=/opt/wine-sg/bin/wine test/cdowner-gate.sh
# Mutants: SG_MUTANT_CD_NO_DEVICE_GIVEN (dlls/ntdll/unix/file.c), SG_MUTANT_CD_ANY_DEVICE
# (dlls/mountmgr.sys/cdrom.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
for t in gcc x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc; do
    command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
[ "$(id -u)" != 0 ] || { echo "SKIP: root may open anything"; exit 77; }
T=$(mktemp -d /var/tmp/sg-cdowner.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER TMPDIR=/var/tmp
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
{ gcc -shared -fPIC -O1 -o "$T/shim.so" "$HERE/cdowner-shim.c" -ldl &&
    x86_64-w64-mingw32-gcc -O1 -o "$T/cdown64.exe" "$HERE/cdowner-probe.c" &&
    i686-w64-mingw32-gcc -O1 -o "$T/cdown32.exe" "$HERE/cdowner-probe.c"; } || { echo "FAIL  the probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINE" reg add 'HKLM\Software\Wine\Drives' /v d: /d cdrom /f >/dev/null 2>&1
"$WINESERVER" -w
{ printf 'THEDISC.'; head -c 1M /dev/zero; } > "$T/cd"
{ printf 'NOTMINE.'; head -c 1M /dev/zero; } > "$T/cd.other"
mkdir "$T/disc"
ln -s "$T/cd" "$WINEPREFIX/dosdevices/d::"
ln -s "$T/disc" "$WINEPREFIX/dosdevices/d:"
export SG_FAKE_CD="$T/cd" LD_PRELOAD="$T/shim.so"
RC=0
check() { if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1: '$2'"; RC=1; fi; }
run() { SG_FAKE_CD_GIVE=${2:-} timeout -s KILL 120 "$WINE" "$T/$1.exe" 2>/dev/null </dev/null | tr -d '\r' | tr '\n' ' '; }
"$WINE" cmd /c ver >/dev/null 2>&1   # the services are up, without SG_FAKE_CD_GIVE
for p in cdown64 cdown32; do
    echo "== $p"
    rm -f "$T/cd.log"
    check "the program opens and reads the drive" "$(run $p)" 'letter read THEDISC. cdrom0 read THEDISC. '
    check "it opened it itself: no other process did" "$(sort -u "$T/cd.log" 2>/dev/null | tr '\n' ' ')" "$p.exe "
    chmod 000 "$T/cd"
    check "a drive Linux refuses the program stays shut" "$(run $p)" 'letter error 5 cdrom0 error 5 '
    chmod 644 "$T/cd"
    check "the driver takes no other file than the drive" "$(run $p other)" 'letter error 5 cdrom0 error 5 '
    check "... nor the drive without a right to it (O_PATH)" "$(run $p path)" 'letter error 5 cdrom0 error 5 '
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
