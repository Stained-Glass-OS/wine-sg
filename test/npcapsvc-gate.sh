#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The "npcap" service runs when packet capture is available, as with Npcap on Windows (wine-sg
# 8468). Wireshark asks the service control manager about it, and when it is not running, its
# welcome page says "The NPF driver isn't running". Here capture is sg-session's sg-netcap,
# through wpcap (8464). The service runs when sg-netcap is installed and is stopped when it is not.
# The gate names its helper in the service's Parameters\SgNetcapPath.
#   WINE=/opt/wine-sg/bin/wine test/npcapsvc-gate.sh
# Mutant: SG_MUTANT_NPCAP_ALWAYS_RUNS (dlls/npcap.sys/npcap.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: mingw not installed"; exit 77; }
RC=0
T=$(mktemp -d /var/tmp/sg-npcapsvc.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINESERVER
export WINEDLLOVERRIDES="mscoree,mshtml=;${WINEDLLOVERRIDES:-}"
unset DISPLAY XAUTHORITY WAYLAND_DISPLAY
# shellcheck disable=SC2317  # invoked via trap
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/probe.exe" "$HERE/npcapsvc-probe.c" -ladvapi32 || { echo "FAIL  probe did not build"; exit 1; }
printf '#!/bin/sh\nexit 0\n' > "$T/sg-netcap"; chmod 755 "$T/sg-netcap"

timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
probe() { timeout 60 "$WINE" "$T/probe.exe" 2>/dev/null | tr -d '\r'; }
restart() {   # the service reads its Parameters when it starts
    timeout 60 "$WINE" sc stop npcap >/dev/null 2>&1
    timeout 60 "$WINE" sc start npcap >/dev/null 2>&1
}

# no sg-netcap (none on this host, and none named): the service is stopped, as with no Npcap driver
if [ ! -e /usr/libexec/stained-glass/sg-netcap ]; then
    out=$(probe)
    case "$out" in "state=1 running=0") echo "PASS  no sg-netcap: the npcap service is stopped" ;;
        *) echo "FAIL  no sg-netcap: $out (wanted state=1 running=0)"; RC=1 ;; esac
fi

# with the helper: the service runs
"$WINE" reg add 'HKLM\System\CurrentControlSet\Services\npcap\Parameters' /v SgNetcapPath /d "$T/sg-netcap" /f >/dev/null 2>&1
restart
out=$(probe)
case "$out" in "state=4 running=1") echo "PASS  sg-netcap installed: the npcap service is running" ;;
    *) echo "FAIL  sg-netcap installed: $out (wanted state=4 running=1)"; RC=1 ;; esac

# the helper gone: stopped again
"$WINE" reg add 'HKLM\System\CurrentControlSet\Services\npcap\Parameters' /v SgNetcapPath /d "$T/no-such-helper" /f >/dev/null 2>&1
restart
out=$(probe)
case "$out" in "state=1 running=0") echo "PASS  sg-netcap removed: the npcap service is stopped" ;;
    *) echo "FAIL  sg-netcap removed: $out (wanted state=1 running=0)"; RC=1 ;; esac
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
