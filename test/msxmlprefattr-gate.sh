#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# An attribute made with a prefix and a namespace (createNode NODE_ATTRIBUTE
# "p:a", uri) and set with setAttributeNode keeps its namespace, as in
# Windows' MSXML: getQualifiedItem / removeQualifiedItem find it by its local
# name and uri, and the element's xml declares the prefix (wine-sg 3068;
# Windows.Data.Xml.Dom SetAttributeNS). test/msxmlprefattr-probe.c.
#   WINE=/opt/wine-sg/bin/wine test/msxmlprefattr-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW missing"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-msxmlprefattr.XXXXXX)
cleanup() { WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/prefix" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -municode -o "$T/msxmlprefattr-probe.exe" "$HERE/msxmlprefattr-probe.c" -lole32 -loleaut32 -luuid ||
    { echo "FAIL  the probe did not build"; exit 1; }
mkdir -p "$T/prefix"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;${WINEDLLOVERRIDES:-}" WINESERVER
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
rm -f "$WINEPREFIX/dosdevices/z:"
cp "$T/msxmlprefattr-probe.exe" "$WINEPREFIX/drive_c/"
out=$(cd "$WINEPREFIX/drive_c" && timeout -s KILL 120 "$WINE" msxmlprefattr-probe.exe 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
RC=0
chk() { if printf '%s\n' "$out" | grep -qxE -- "$1"; then printf 'PASS  %s\n' "$2"; else printf 'FAIL  %s\n' "$2"; RC=1; fi; }
chk 'loaded 1' "the document loads"
chk 'created 1' "createNode makes the prefixed attribute"
chk 'set 1' "setAttributeNode takes it"
chk 'qualified_found 1' "getQualifiedItem finds it by local name and namespace"
chk 'found_uri urn:x' "it keeps its namespace"
chk 'found_name p:a' "and its prefixed name"
chk 'other_uri_found 0' "another namespace does not find it"
chk 'xml <root (xmlns:p="urn:x" p:a="v"|p:a="v" xmlns:p="urn:x")/>' "the element's xml declares the prefix"
chk 'reloaded 1' "the xml reloads"
chk 'reloaded_found 1' "with the attribute in its namespace"
chk 'removed 1' "removeQualifiedItem removes it"
chk 'gone 1' "and it is gone"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
