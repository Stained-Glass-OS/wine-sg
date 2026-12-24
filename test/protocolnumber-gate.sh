#!/bin/sh
# The server protocol's number is made from the protocol (build.sh, number_server_protocol): the same protocol has
# the same number however often it is built, any change of it another one, always above every number released with
# Wine 10.0 (885 was the last) or upstream. wine-sg-redirect and ntdll tell a running server of an old package by it.
#   test/protocolnumber-gate.sh            the function, on a small header
#   SG_INSTALLED=DIR test/protocolnumber-gate.sh   and an unpacked package (DIR/opt/wine-sg): its wineserver and every
#                                          ntdll.so (one serves 64- and 32-bit programs) carry the number it names
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
T=$(mktemp -d /var/tmp/sg-protocolnumber.XXXXXX)
trap 'rm -rf "$T"' EXIT INT TERM
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
sed -n '/^number_server_protocol() {$/,/^}$/p' "$HERE/../build.sh" > "$T/f.sh"
[ -s "$T/f.sh" ] || { echo "FAIL  build.sh has no number_server_protocol"; exit 1; }
grep -q '^    number_server_protocol "' "$HERE/../build.sh" && pass "build.sh numbers the tree it prepares" || fail "build.sh does not call it"
number() {  # number EXTRA-LINE VERSION: the number a header gets
    mkdir -p "$T/include/wine"
    { echo 'struct request_header { int req; };'; [ -z "$1" ] || echo "$1"; echo "#define SERVER_PROTOCOL_VERSION $2"; } > "$T/include/wine/server_protocol.h"
    bash -c '. "$1"; number_server_protocol "$2"' - "$T/f.sh" "$T" || { echo failed; return; }
    sed -n 's/^#define SERVER_PROTOCOL_VERSION //p' "$T/include/wine/server_protocol.h"
}
a=$(number '' 993); b=$(number '' 994); c=$(number 'struct new_request { int x; };' 994)
[ "$a" -ge 100000 ] && [ "$a" -le 2147483647 ] && pass "above every released number: $a" || fail "number '$a'"
[ "$a" = "$b" ] && pass "the same protocol, the same number" || fail "the same protocol gave $a and $b"
[ "$a" != "$c" ] && pass "a changed protocol, another number" || fail "a changed protocol kept $a"
[ "$c" = "$(number 'struct new_request { int x; };' "$c")" ] && pass "numbered again: unchanged" || fail "numbering twice changes it"
if [ -n "${SG_INSTALLED:-}" ]; then
    P=$SG_INSTALLED/opt/wine-sg
    N=$(cat "$P/share/wine/sg-server-protocol" 2>/dev/null)
    [ "${N:-0}" -ge 100000 ] && pass "the package says $N" || fail "the package says '${N:-nothing}'"
    for f in "$P/bin/wineserver" "$P"/lib/wine/*-unix/ntdll.so; do
        python3 -I -c 'import struct, sys; sys.exit(struct.pack("<I", int(sys.argv[2])) not in open(sys.argv[1], "rb").read())' "$f" "${N:-0}" &&
            pass "... and so does ${f#"$P"/}" || fail "${f#"$P"/} has another number"
    done
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
