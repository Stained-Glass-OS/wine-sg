#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A file's icon image is its icon (patches/sg/8328; ledger i1424). IShellItemImageFactory::GetImage
# with SIIGBF_ICONONLY -- and the icon used when a file type has no thumbnail -- returned S_OK and an
# empty bitmap: the image list's bitmap was BitBlt'd from a second DC it could not be selected into.
# Flow Launcher's program results showed no icons. test/iconimage-probe.c on notepad.exe and a text
# file: the bitmaps have drawn, non-transparent pixels.
#   WINE=/opt/wine-sg/bin/wine test/iconimage-gate.sh
# Mutant: SG_MUTANT_ICON_IMAGE_BLIT (dlls/shell32/thumbnail.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
T=$(mktemp -d /var/tmp/sg-iconimage.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -municode -o "$T/iconimage-probe.exe" "$HERE/iconimage-probe.c" -lshell32 -lole32 -luuid -lgdi32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
echo hello > "$WINEPREFIX/drive_c/note.txt"
out=$(timeout -s KILL 120 "$WINE" "$T/iconimage-probe.exe" 'C:\windows\notepad.exe' 'C:\note.txt' 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
n=0
printf '%s\n' "$out" | grep ': hr ' > "$T/lines"
while IFS= read -r l; do
    n=$((n + 1))
    a=$(printf '%s' "$l" | sed -n 's/.*alpha>0 \([0-9]*\).*/\1/p')
    what=$(printf '%s' "$l" | sed 's/: hr.*//')
    case "$l" in
        *": hr 00000000 "*) if [ "${a:-0}" -gt 50 ]; then echo "PASS  $what: the icon ($a visible pixels)"
                            else echo "FAIL  $what: an empty image ($a visible pixels)"; RC=1; fi ;;
        *) echo "FAIL  $what: $(printf '%s' "$l" | sed 's/.*: hr/hr/')"; RC=1 ;;
    esac
done < "$T/lines"
[ "$n" = 6 ] || { echo "FAIL  expected 6 images, got $n"; RC=1; }
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
