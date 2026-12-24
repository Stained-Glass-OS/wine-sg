#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A program that registers its window class with only a large icon has the icon resource's own small image in
# its title bar, as on Windows (Wine 12's create_small_icon shrank the 32x32 one: Notepad2's icon was a
# speckled block). 64- and 32-bit; test/smallicon-probe.c.
#   WINE=/opt/wine-sg/bin/wine test/smallicon-gate.sh
# Mutant (dlls/win32u/cursoricon.c): SG_MUTANT_SMALL_ICON_SHRUNK.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
for t in python3 x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc x86_64-w64-mingw32-windres i686-w64-mingw32-windres; do
    command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-smallicon.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER TMPDIR=/var/tmp
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T" "${SG_GATE_HOME:-$T}"; }
trap cleanup EXIT INT TERM
sg_gate_display || exit $?
# two icons, each a 32x32 red image and a 16x16 one in its own colour (32-bit, opaque)
python3 - "$T" <<'PY'
import struct, sys
def image(n, bgra):
    return (struct.pack('<IiiHHIIiiII', 40, n, n * 2, 1, 32, 0, 0, 0, 0, 0, 0) + bytes(bgra) * (n * n)
            + b'\0' * (((n + 31) // 32) * 4 * n))
for name, small in (('one', (255, 0, 0, 255)), ('two', (0, 255, 0, 255))):
    images = [(32, image(32, (0, 0, 255, 255))), (16, image(16, small))]
    out, pos = struct.pack('<HHH', 0, 1, len(images)), 6 + 16 * len(images)
    for n, data in images:
        out += struct.pack('<BBBBHHII', n, n, 0, 0, 1, 32, len(data), pos)
        pos += len(data)
    open('%s/%s.ico' % (sys.argv[1], name), 'wb').write(out + b''.join(d for _, d in images))
PY
printf '1 ICON "one.ico"\n2 ICON "two.ico"\n' > "$T/icons.rc"
for a in x86_64 i686; do
    (cd "$T" && "$a-w64-mingw32-windres" icons.rc "icons-$a.o") &&
        "$a-w64-mingw32-gcc" -O1 -o "$T/$a.exe" "$HERE/smallicon-probe.c" "$T/icons-$a.o" -lgdi32 -luser32 ||
        { echo "FAIL  the probe did not build"; exit 1; }
done
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
RC=0
for a in x86_64 i686; do
    echo "== $a"
    out=$(timeout -s KILL 120 "$WINE" "$T/$a.exe" 2>/dev/null </dev/null | tr -d '\r')
    printf '%s\n' "$out"
    printf '%s\n' "$out" | grep -qx 'RESULT: PASS' || RC=1
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
