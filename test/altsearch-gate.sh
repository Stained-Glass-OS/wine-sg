#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# LoadLibraryEx with LOAD_WITH_ALTERED_SEARCH_PATH and a bare DLL name works in a process that set default
# DLL directories (patches/sg/8553). The loader added the DLL's own folder (LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR)
# to the default directories whatever the name, and that flag needs a fully qualified name: every such load
# failed with ERROR_INVALID_PARAMETER. JNA loads its Windows libraries so ("shell32", altered search path):
# JetBrains Toolbox stopped at start ("Unable to load library 'shell32': Invalid parameter", Failed to
# initialize Toolbox JVM application: 107). A fully qualified name still gets its folder, and the altered
# search path together with a LOAD_LIBRARY_SEARCH flag is still refused, as on Windows.
#   WINE=/opt/wine-sg/bin/wine test/altsearch-gate.sh
# Mutant: SG_MUTANT_ALTSEARCH_DLL_DIR (dlls/ntdll/loader.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null && command -v i686-w64-mingw32-gcc >/dev/null || { echo "SKIP: needs mingw"; exit 77; }
T=$(mktemp -d /var/tmp/sg-altsearch.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$(sg_wineserver)" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
for a in x86_64 i686; do
    TMPDIR=/var/tmp $a-w64-mingw32-gcc -O2 -o "$T/probe-$a.exe" "$HERE/altsearch-probe.c" || { fail "the $a probe did not build"; exit 1; }
done
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
C="$WINEPREFIX/drive_c"
cp "$T"/probe-*.exe "$C/"
for a in x86_64 i686; do
    out=$( (cd "$C" && timeout -s KILL 120 "$WINE" "C:\\probe-$a.exe" 2>/dev/null | tr -d '\r') )
    printf '%s\n' "$out" | grep -qx 'Before=1 0' && pass "$a: a bare name with the altered search path loads" \
        || fail "$a: before default directories: $(printf '%s' "$out" | tr '\n' ' ')"
    printf '%s\n' "$out" | grep -qx 'Bare=1 0' && pass "$a: ...and still loads once the process set default DLL directories (JNA's \"shell32\")" \
        || fail "$a: bare name with default directories: $(printf '%s' "$out" | tr '\n' ' ')"
    printf '%s\n' "$out" | grep -qx 'Full=1 0' && pass "$a: a fully qualified name with the altered search path loads" \
        || fail "$a: full name: $(printf '%s' "$out" | tr '\n' ' ')"
    printf '%s\n' "$out" | grep -qx 'Both=0 87' && pass "$a: the altered search path with a LOAD_LIBRARY_SEARCH flag is still refused (87)" \
        || fail "$a: both flags: $(printf '%s' "$out" | tr '\n' ' ')"
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
