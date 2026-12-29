#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
. "$(dirname "$0")/view-unpriv.sh"
# The owner of a file for a program in a user namespace (7910): asked of the server, which is outside. In a view
# (sg-ns: the user mapped to themselves) root and every other account read as the overflow id to stat();
# FileStatLxInformation must give what a plain stat outside gives. A server that is itself in a view is not
# believed: the local value stays. Outside a user namespace nothing is asked.
#   WINE=/opt/wine-sg/bin/wine test/viewowner-gate.sh       Mutant: SG_MUTANT_VIEW_OWNER_LOCAL (ntdll/unix/file.c)
# Needs sg-ns (SG_NS, or on PATH); skips without it. Started as root it runs as uid 65534 (view-unpriv.sh).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"; WS=$(sg_wineserver)
SGNS="${SG_NS:-$(command -v sg-ns 2>/dev/null)}"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
[ -n "$SGNS" ] && [ -x "$SGNS" ] || { echo "SKIP: no sg-ns (SG_NS)"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
T=$(mktemp -d /var/tmp/sg-viewowner.XXXXXX); mkdir -p "$T/v"
export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" DISPLAY= SG_WINE_VIEWS=0
export SG_NS_SOCKET="$T/no-server" SG_DEFENDER_SOCKET="$T/no-defender"
V() { "$SGNS" -e "mount tmpfs $T/v" . "$@"; }
[ "$(V readlink /proc/self/ns/user 2>/dev/null)" != "$(readlink /proc/self/ns/user)" ] || { rm -rf "$T"; echo "SKIP: views are no user namespace for this account"; exit 77; }
P1=$T/p1; P2=$T/p2
trap 'WINEPREFIX=$P1 "$WS" -k 2>/dev/null; WINEPREFIX=$P2 V "$WS" -k 2>/dev/null; sg_kill_prefix "$P1"; sg_kill_prefix "$P2"; rm -rf "$T"' EXIT INT TERM
x86_64-w64-mingw32-gcc -O2 -w -o "$T/lx.exe" "$HERE/viewowner-probe.c" -lntdll || { echo "FAIL  probe did not build"; exit 1; }
echo mine > "$T/own.txt"
OTHER=/etc/hostname; [ -e "$OTHER" ] || OTHER=/etc/passwd
d() { printf 'Z:%s' "$1" | tr / '\\'; }
want="$(stat -c %u:%g "$OTHER") $(stat -c %u:%g "$T/own.txt") "
lx() { "$@" timeout -s KILL 60 "$WINE" "$(d "$T/lx.exe")" "$(d "$OTHER")" "$(d "$T/own.txt")" 2>/dev/null | tr -d '\r' | tr '\n' ' '; }
RC=0
is() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$1', got '$2'"; RC=1; fi; }
export WINEPREFIX="$P1"
mkdir -p "$P1"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WS" -w; "$WS" -p; sleep 1
is "$want" "$(lx)" "outside: the owners are stat()'s"
is "$want" "$(lx V)" "in a view, the server outside: the same owners (another account's file too)"
# who is asked: nobody outside a user namespace, the server inside one. The server writes down the requests of
# a client that asks for it (WINEDEBUG=+server), on its own stderr, which is that of the client that starts it.
# (in a subshell: an assignment before a shell function's name stays set in dash)
traced() { "$WS" -k 2>/dev/null; sleep 1
    ( export WINEDEBUG=+server; "$@" timeout -s KILL 60 "$WINE" "$(d "$T/lx.exe")" "$(d "$OTHER")" "$(d "$T/own.txt")" >/dev/null 2>"$T/server.trace" ); sleep 0.5
    "$@" "$WS" -k 2>/dev/null; sleep 1; }
asked() { traced "$@"; grep -c 'sg_get_fd_owner(' "$T/server.trace"; }
all() { traced "$@"; grep -c ': *[a-z_]*( ' "$T/server.trace"; }
[ "$(all)" -gt 100 ] && echo "PASS  (the client's requests can be counted here)" || { echo "FAIL  no request trace: the two rows below would mean nothing"; RC=1; }
is "0" "$(asked)" "outside a user namespace the server is not asked for an owner"
[ "$(asked V)" -ge 2 ] && echo "PASS  in a view it is asked (for each of the two files at least)" || { echo "FAIL  in a view the server was not asked"; RC=1; }
"$WS" -p; sleep 1
"$WS" -k; sleep 1
if [ "$(stat -c %u "$OTHER")" != "$(id -u)" ]; then
    ov=$(cat /proc/sys/kernel/overflowuid); og=$(cat /proc/sys/kernel/overflowgid)
    export WINEPREFIX="$P2"
    mkdir -p "$P2"; SG_WINE_SERVER_MOVED=1 V timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
    is "$ov:$og $(stat -c %u:%g "$T/own.txt") " "$(SG_WINE_SERVER_MOVED=1 lx V)" "the server itself in a view: not believed, the local value stays"
    SG_WINE_SERVER_MOVED=1 V "$WS" -k
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
