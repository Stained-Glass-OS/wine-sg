#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# windows.web JSON batch (patches/sg/2011): test/jsonweb-probe.c parses,
# stringifies and reads JsonValue / JsonObject / JsonArray through the
# WinRT interfaces (declared by hand in the probe), including the errors.
#
#   WINE=/opt/wine-sg/bin/wine test/jsonweb-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Wine 12: upstream's three classes (JsonValue holding a JsonArray / JsonObject,
# the members in upstream's PropertySet map); ours on top (Stringify, strict
# Parse, TryParse, IStringable, IVector / IMap, iterators, views), so the probe
# reaches the collection interfaces through GetArray / GetObject.
# Mutants: json_value.c SG_MUTANT_NUMBER_TYPE (GetNumber without the type
# check), PARSE_TRAILING, STRINGIFY_NOESC; json_array.c BOUNDS_OFF, ITER_NOCHECK,
# JSON_VIEW, INSERT_APPEND, VEC_CLEAR_NOOP (2012/2057). Retired on Wine 12:
# SORT_OFF, SET_NOREPLACE, MAP_REPLACED, MAP_REMOVE_NOOP (the members are
# upstream's PropertySet map: it sorts, replaces and removes itself).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null || { echo "SKIP: needs xvfb-run"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-jsonweb.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/jsonweb-probe.exe" "$HERE/jsonweb-probe.c" \
    -lole32 -lruntimeobject \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/jsonweb-probe.exe" "$WINEPREFIX/drive_c/"
cat > "$T/run.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
timeout -s KILL 180 "$WINE" jsonweb-probe.exe 2>/dev/null </dev/null | tr -d '\r' > "$T/probe.out"
EOS
chmod +x "$T/run.sh"
timeout -s KILL 300 xvfb-run -a -s '-screen 0 1024x768x24' "$T/run.sh"
cat "$T/probe.out"
grep -qx 'RESULT: PASS' "$T/probe.out" && exit 0
grep -q '^RESULT:' "$T/probe.out" || echo 'FAIL  probe did not finish (crashed?)'
exit 1
