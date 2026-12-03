#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# SHFileOperation copies out of a compressed folder (patches/sg/8331). "C:\a.zip\*.*" names the
# archive's contents, as on Windows, where SHFileOperation copies from the shell's namespace:
# AutoHotkey's installer unpacks itself so (DirCopy of a .zip) and installed only its stub before.
# test/zipcopy-probe.c copies "<zip>\*.*", "<zip>\bin\*.md" and "<zip>\bin" out of a zip made here;
# the zip itself still copies as a file.
#   WINE=/opt/wine-sg/bin/wine test/zipcopy-gate.sh
# Mutant: SG_MUTANT_FILEOP_NO_ZIP_SOURCE (dlls/shell32/shlfileop.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v python3 >/dev/null || { echo "SKIP: needs python3"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
T=$(mktemp -d /var/tmp/sg-zipcopy.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -municode -o "$T/zipcopy-probe.exe" "$HERE/zipcopy-probe.c" -lshell32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$T/work"
python3 -I - "$T/work/pack.zip" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], 'w', zipfile.ZIP_DEFLATED) as z:
    z.writestr('a.txt', 'alpha\n' * 50)
    z.writestr('bin/tool.exe', b'MZ' + bytes(4000))
    z.writestr('bin/readme.md', '# readme\n')
    z.writestr('empty/', '')
PY
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
W=$("$WINE" winepath -w "$T/work" 2>/dev/null | tr -d '\r')
out=$(WINEDEBUG=${SG_ZIPCOPY_DEBUG:--all} timeout -s KILL 120 "$WINE" "$T/zipcopy-probe.exe" "$W\\pack.zip" "$W" 2>"${SG_ZIPCOPY_ERR:-/dev/null}" </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
check() { # case expected-line why
    if printf '%s\n' "$out" | grep -qx "$2"; then echo "PASS  $3"; else echo "FAIL  $3 (want: $2)"; RC=1; fi
}
check all 'all ret=0 a.txt bin\\tool.exe bin\\readme.md empty bin' '"<zip>\*.*" copies the archive'"'"'s contents, folders and nested files'
check md 'md ret=0 readme.md' '"<zip>\bin\*.md" copies the matching file only'
check item 'item ret=0 bin\\tool.exe bin\\readme.md bin' '"<zip>\bin" copies the folder'
check plain 'plain copied' 'the .zip itself still copies as a file'
python3 -I -c "import sys; d=open(sys.argv[1],'rb').read(); sys.exit(0 if d==b'MZ'+bytes(4000) else 1)" "$T/work/all/bin/tool.exe" 2>/dev/null \
    && echo "PASS  the extracted file has the archive's bytes" || { echo "FAIL  the extracted file differs from the archive's"; RC=1; }
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
