#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The loader's redirect to the kept Wine inside a user namespace (7911). There "root's file" cannot be
# told by stat(): the redirect is followed only when a loader in the initial user namespace vouched for
# it (SG_WINE_REDIRECT_VOUCHED) and the file still names that directory; outside, nothing changes and
# the variable is never read. "Followed" is seen by a stand-in kept loader that says so.
#   WINE=/opt/wine-sg/bin/wine test/viewredirect-gate.sh     Mutant: SG_MUTANT_REDIRECT_UNVOUCHED (tools/wine, loader)
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
ME=$(id -u); IN="unshare -U --map-user=$ME --map-group=$(id -g)"
$IN true 2>/dev/null || { echo "SKIP: no user namespaces here"; exit 77; }
T=$(mktemp -d /var/tmp/sg-viewredirect.XXXXXX)
trap 'rm -rf "$T"' EXIT INT TERM
K=$T/kept; K2=$T/kept2; mkdir -p "$K/bin" "$K2/bin"
printf '#!/bin/sh\necho "KEPT vouched=${SG_WINE_REDIRECT_VOUCHED:-}"\n' > "$K/bin/wine"; chmod 755 "$K/bin/wine"; cp "$K/bin/wine" "$K2/bin/wine"
F=$T/redirect; echo "$K" > "$F"; chmod 644 "$F"
SG_WINE_REDIRECT_FILE=$F; SG_WINE_REDIRECT_TREE=$(dirname "$(dirname "$(readlink -f "$WINE")")"); SG_WINE_VIEWS=0
export SG_WINE_REDIRECT_FILE SG_WINE_REDIRECT_TREE SG_WINE_VIEWS
unset SG_WINE_REDIRECT_VOUCHED
RC=0
row() { # WANT(kept|own) LABEL CMD...
    want=$1; l=$2; shift 2; out=$("$@" --version 2>&1 | head -n 1)
    # "own" is the installed loader having run and said its version: a loader that fails for any
    # other reason is neither answer
    case "$out" in KEPT*) got=kept ;; wine-[0-9]*) got=own ;; *) got="failed" ;; esac
    if [ "$got" = "$want" ]; then echo "PASS  $l"; else echo "FAIL  $l: wanted $want, the loader said '$out'"; RC=1; fi; }
if [ "$(tr -s ' \t' ' ' < /proc/self/uid_map | sed 's/^ //')" != "0 0 4294967295" ]; then
    # already inside a user namespace (a container, unshare -r): there is no initial-namespace row to make here
    echo "NOTE  not in the initial user namespace: its rows are left out"
elif [ "$ME" = 0 ]; then
    # root's own file IS root's file: the unchanged rule follows it
    row kept "initial namespace, root's file: followed, as before" "$WINE"
    # what the loader outside tells its children: the directory, after every test passed; never what it was given
    is() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$1', got '$2'"; RC=1; fi; }
    is "KEPT vouched=$K" "$("$WINE" --version 2>&1 | head -n 1)" "the loader outside vouches for the directory it follows"
    is "KEPT vouched=$K" "$(SG_WINE_REDIRECT_VOUCHED=/forged "$WINE" --version 2>&1 | head -n 1)" "...and does not pass on what it was given"
else
    row own  "initial namespace, the user's own file: not followed (only root's is)" "$WINE"
    row own  "initial namespace, the variable forged: still not followed" env SG_WINE_REDIRECT_VOUCHED="$K" "$WINE"
fi
row kept "in a user namespace, vouched for, the file names that directory: followed" $IN env SG_WINE_REDIRECT_VOUCHED="$K" "$WINE"
row own  "in a user namespace, nobody vouched and nobody outside to ask: not followed" $IN "$WINE"
row own  "vouched for another directory: not followed" $IN env SG_WINE_REDIRECT_VOUCHED="$K2" "$WINE"
echo "$K2" > "$F"
row own  "vouched, but the file names another directory now: not followed" $IN env SG_WINE_REDIRECT_VOUCHED="$K" "$WINE"
rm -f "$F"
row own  "vouched, but the file is gone: not followed" $IN env SG_WINE_REDIRECT_VOUCHED="$K" "$WINE"
echo "$K" > "$F"; chmod 664 "$F"
row own  "vouched, the file writable by its group: not followed" $IN env SG_WINE_REDIRECT_VOUCHED="$K" "$WINE"
chmod 644 "$F"; chmod 775 "$K/bin/wine"
row own  "vouched, the kept loader writable by its group: not followed" $IN env SG_WINE_REDIRECT_VOUCHED="$K" "$WINE"
chmod 755 "$K/bin/wine"
row own  "SG_WINE_REDIRECT=0, vouched: not followed" $IN env SG_WINE_REDIRECT_VOUCHED="$K" SG_WINE_REDIRECT=0 "$WINE"
if [ "$ME" != 0 ]; then
    row own  "the user mapped to 0 (their file reads as root's), nobody vouched: not followed" unshare -U --map-user=0 --map-group=0 "$WINE"
fi
# --- nobody vouched, and a loader outside can be asked (7915): the session's shell entered its view before
# the update came; what it starts now must use the kept tree. Needs root's redirect file (so: root), the
# installed sg-ns (the loader runs /usr/bin/sg-ns and nothing else) and its server.
SK=0
if [ "$ME" = 0 ] && [ -x /usr/bin/sg-ns ] && /usr/bin/sg-ns -h 2>/dev/null | grep -q -- ' -o ' \
   && [ "$(tr -s ' \t' ' ' < /proc/self/uid_map | sed 's/^ //')" = "0 0 4294967295" ]; then
    mkdir -p "$T/run" "$T/rec"; chmod 700 "$T/run"; : > "$T/rec/linux"
    export SG_NS_SOCKET="$T/run/spawn" SG_NS_PATH="$T/rec"
    /usr/bin/sg-ns -s & SRV=$!
    trap 'kill $SRV 2>/dev/null; rm -rf "$T"' EXIT INT TERM
    n=0; while [ ! -S "$SG_NS_SOCKET" ] && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
    row kept "in a user namespace, nobody vouched, a loader outside is asked: followed" $IN "$WINE"
    echo "$K2" > "$F"; chmod 775 "$K2/bin/wine"
    row own  "...asked, but the loader outside would not follow (the kept loader is not root's alone): not followed" $IN "$WINE"
    chmod 755 "$K2/bin/wine"; echo "$K" > "$F"
    row own  "...asked with SG_WINE_REDIRECT=0: not followed" $IN env SG_WINE_REDIRECT=0 "$WINE"
    kill $SRV 2>/dev/null; sleep 0.3
    row own  "...and with nobody outside to ask (no server): not followed" $IN "$WINE"
else
    echo "SKIP  asking a loader outside: needs root (root's redirect file), the installed sg-ns with -o, and its server"; SK=1
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
[ "$RC" = 0 ] && [ "$SK" = 1 ] && exit 77
exit "$RC"
