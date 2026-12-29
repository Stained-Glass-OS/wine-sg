#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Who wpcap lets capture (7912): the server's word (the token's user is SYSTEM, or the token is elevated), not a
# uid number. A capture libpcap refuses is handed to the sg-netcap helper for an administrator's token only; a
# stand-in helper (WINE_SG_NETCAP) notes when it is started. A user who maps themselves to the SYSTEM account's
# number in a user namespace must not get it started.
# On an installed machine, as root, also: the SYSTEM account in the machine's prefix IS let through (the row
# that a wpcap refusing everybody fails). An elevated administrator: VM row (it takes the consent prompt).
#   WINE=/opt/wine-sg/bin/wine test/viewcapture-gate.sh      Mutant: a test of the uid number instead
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"; WS=$(sg_wineserver)
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
N=$(id -u sgsystem 2>/dev/null) || N=4242     # the account's number where there is one
unshare -r -m true 2>/dev/null || { echo "SKIP: no user namespaces here"; exit 77; }
T=$(mktemp -d /var/tmp/sg-viewcapture.XXXXXX)
export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" DISPLAY= SG_WINE_VIEWS=0 SG_DEFENDER_SOCKET="$T/no-defender"
P1=$T/p1; P2=$T/p2
trap 'WINEPREFIX=$P1 "$WS" -k 2>/dev/null; sg_kill_prefix "$P1"; sg_kill_prefix "$P2"; rm -rf "$T"' EXIT INT TERM
x86_64-w64-mingw32-gcc -O2 -w -o "$T/pc.exe" "$HERE/viewcapture-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
printf '#!/bin/sh\necho called >> %s\nexit 1\n' "$T/helper.log" > "$T/helper"; chmod 755 "$T/helper"
export WINE_SG_NETCAP="$T/helper"
d() { printf 'Z:%s' "$1" | tr / '\\'; }
RC=0
row() { # LABEL then how to run
    l=$1; shift; rm -f "$T/helper.log" "$T/pc.out"; "$@" > "$T/pc.out" 2>&1
    said=$(tr -d '\r' < "$T/pc.out" | tail -n 1 | cut -c1-60)
    # the probe says "opened ..." or "refused ...": anything else is a probe that did not get to try
    case "$said" in opened*|refused*) ;; *) echo "FAIL  $l: the probe said '$said'"; RC=1; return ;; esac
    if [ -s "$T/helper.log" ]; then echo "FAIL  $l: the helper was started   [$said]"; RC=1; else echo "PASS  $l   [$said]"; fi; }
yes_row() { # LABEL then how to run: the helper must be started
    l=$1; shift; rm -f "$T/helper.log" "$T/pc.out"; "$@" > "$T/pc.out" 2>&1
    said=$(tr -d '\r' < "$T/pc.out" | tail -n 1 | cut -c1-60)
    if [ -s "$T/helper.log" ]; then echo "PASS  $l   [$said]"; else echo "FAIL  $l: the helper was NOT started   [$said]"; RC=1; fi; }
export WINEPREFIX="$P1"
mkdir -p "$P1"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WS" -w
row "an ordinary start: no administrator's token, the capture helper is not started" timeout -s KILL 60 "$WINE" "$(d "$T/pc.exe")"
"$WS" -k
# under a map that gives the caller the account's number (with a /tmp of its own: the server directory there
# is named by that number)
cat > "$T/m.sh" <<X
export WINEPREFIX=$P2; mkdir -p $P2
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
timeout -s KILL 60 "$WINE" '$(d "$T/pc.exe")'
"$WS" -k >/dev/null 2>&1
X
printf 'mount -t tmpfs -o mode=1777 none /tmp || exit 1\nexec unshare -U --map-user=%s --map-group=0 sh %s\n' "$N" "$T/m.sh" > "$T/outer.sh"
row "mapped to the SYSTEM account's number ($N) in a user namespace: still no administrator, no helper" timeout -s KILL 400 unshare -r -m --propagation private sh "$T/outer.sh"
# --- who IS let through: SYSTEM, in the machine's prefix. Only where there is one (an installed machine) and
# this is root, who can run a program as the SYSTEM account; elsewhere nobody is an administrator and the row
# cannot be made (a gate that only ever saw refusals would pass a wpcap that refuses everybody).
SK=0
if [ "$(id -u)" = 0 ] && id sgsystem >/dev/null 2>&1 && [ -d /var/lib/stained-glass/prefix ] && command -v runuser >/dev/null \
   && [ "$(tr -s ' \t' ' ' < /proc/self/uid_map | sed 's/^ //')" = "0 0 4294967295" ]; then
    chmod 755 "$T"; chmod 644 "$T/pc.exe"; chmod 777 "$T"; : > "$T/helper.log"; chmod 666 "$T/helper.log"
    yes_row "the SYSTEM account in the machine's prefix: the capture helper is started" \
        runuser -u sgsystem -- env HOME=/var/lib/stained-glass WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all WINE_SG_NETCAP="$T/helper" SG_WINE_VIEWS=0 \
        timeout -s KILL 60 "$WINE" "$(d "$T/pc.exe")"
else
    echo "SKIP  the SYSTEM account's capture (needs root, the sgsystem account and the machine's prefix: an installed machine)"; SK=1
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
[ "$RC" = 0 ] && [ "$SK" = 1 ] && exit 77
exit "$RC"
