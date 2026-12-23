#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# dbghelp skips inline sites it cannot resolve without losing its place
# (patches/sg/0634). An S_INLINESITE whose inlinee is not in the PDB's IPI
# stream (LTCG builds reference other modules' ids: OBS Studio) is skipped to
# its S_INLINESITE_END -- and the jump was computed from the END record's
# bytes and without its length field, so the walk went on in the middle of
# records: obs.dll's PDB gave 10.7 million bogus symbols, gigabytes and 2
# minutes, then an assertion that aborted the program loading them (OBS's
# crash handler, winedbg). The gate builds a DLL and its PDB (clang, lld)
# whose first function holds two such nested sites; the function after them
# must be read, and nothing else invented.
#
#   WINE=/opt/wine-sg/bin/wine test/dbghelpinline-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: mingw-w64 not installed"; exit 77; }
for t in llvm-pdbutil clang ld.lld; do command -v $t >/dev/null || { echo "SKIP: $t (llvm, clang, lld) not installed"; exit 77; }; done
command -v python3 >/dev/null || { echo "SKIP: python3 not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
unset DISPLAY WAYLAND_DISPLAY

T=$(mktemp -d /var/tmp/sg-dbghelpinline.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
# a realistic PDB (Wine 12's reader, as Windows' dbghelp, finds functions through the globals stream's
# S_PROCREF and addresses through the section contributions, which a yaml2pdb PDB lacks): clang
# with CodeView and lld write one whose first function inlines a function that inlines another --
# two nested S_INLINESITE records; their inlinee ids are then turned into ones outside the PDB's
# IPI stream, as an LTCG build's ids of other modules are
cat > "$T/t.c" <<'EOF'
static int g_k = 3;
static inline __attribute__((always_inline)) int inner_step(int x) { return x * g_k + 7; }
static inline __attribute__((always_inline)) int outer_step(int x) { return inner_step(x) ^ (x >> 1); }
int __declspec(dllexport) before_inline(int x) { return outer_step(x) + 1; }
int __declspec(dllexport) after_inline(int x) { return x * 2 + g_k; }
EOF
(cd "$T" && TMPDIR=/var/tmp clang --target=x86_64-w64-mingw32 -gcodeview -g -O2 -shared -fuse-ld=lld \
    -Wl,--pdb=t.pdb -o t.dll t.c) >/dev/null 2>&1 &&
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O2 -o "$T/inl.exe" "$HERE/dbghelpinline-probe.c" -ldbghelp ||
    { fail "probe did not build"; exit 1; }
python3 - "$T/t.pdb" <<'EOF'
import sys, struct
# each S_INLINESITE (0x114d) record's inlinee -> 0x80000001, 0x80000002 (ids not in the IPI stream)
d = bytearray(open(sys.argv[1], 'rb').read())
n = 0; i = 0
while (i := d.find(b'\x4d\x11', i)) >= 0:
    if i >= 2 and i + 14 <= len(d):
        reclen = struct.unpack_from('<H', d, i - 2)[0]
        if 14 <= reclen <= 64 and reclen % 4 == 2 and 0x1000 <= struct.unpack_from('<I', d, i + 10)[0] < 0x10000:
            n += 1
            struct.pack_into('<I', d, i + 10, 0x80000000 + n)
    i += 2
open(sys.argv[1], 'wb').write(d)
EOF
llvm-pdbutil dump --symbols --globals --section-contribs "$T/t.pdb" > "$T/t.dump" 2>&1
[ "$(grep -c 'inlinee = 0x8000000[12], parent' "$T/t.dump")" = 2 ] &&
    grep -q "S_PROCREF .*after_inline" "$T/t.dump" && grep -q 'SC\[.text\]' "$T/t.dump" ||
    { fail "the test PDB was not made as planned"; exit 1; }

timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/t.dll" "$T/t.pdb" "$T/inl.exe" "$WINEPREFIX/drive_c/"
out=$(timeout 120 "$WINE" 'C:\inl.exe' 'C:\t.dll' 2>/dev/null | tr -d '\r')
printf '      %s\n' $out
v() { printf '%s\n' "$out" | sed -n "s/^$1=//p"; }
[ "$(v before)" = 1 ] && pass "the function holding the inline sites is read" || fail "before_inline: $(v before)"
[ "$(v after)" = 1 ] && pass "the function after the sites they cannot resolve is read" || fail "after_inline: $(v after)"
[ "$(v symbols)" -le 6 ] 2>/dev/null && pass "and nothing is invented ($(v symbols) symbols)" || fail "symbols: $(v symbols)"
exit $RC
