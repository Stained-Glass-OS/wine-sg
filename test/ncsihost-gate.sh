#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The connectivity probe asks Stained Glass's own host, never Microsoft's (patches/sg/8750; David
# 2026-11-28). NlaSvc\Parameters\Internet (Windows' value names) in:
#   1. a new prefix: ActiveWebProbeHost/Path/Content and their V6 values, ActiveDnsProbeHost/Content
#      and V6 are ours (freesoft.page, connecttest.txt, "Stained Glass Connect Test"), no value names
#      a Microsoft host;
#   2. a prefix made before (Windows' values, which wine.inf does not overwrite): once the machine's
#      nsiproxy runs, every one of Windows' old values is ours, and a host an administrator chose
#      (ActiveDnsProbeHost probe.example.org) is kept.
#   WINE=... test/ncsihost-gate.sh
#   mutant: SG_MUTANT_NCSI_WINDOWS_HOST (dlls/nsiproxy.sys/tcpipreg.c): 2 fails
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER=$(sg_wineserver)
export WINESERVER
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-ncsihost.XXXXXX) || exit 1
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" DISPLAY=
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
RC=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; RC=1; }
K='HKLM\System\CurrentControlSet\Services\NlaSvc\Parameters\Internet'
q() { "$WINE" reg query "$K" /v "$1" 2>/dev/null | tr -d '\r' | sed -n "s/^ *$1 *REG_SZ *//p"; }
expect() {   # expect NAME VALUE...: each NAME has VALUE
    while [ $# -ge 2 ]; do
        v=$(q "$1")
        [ "$v" = "$2" ] || { echo "      $1 is \"$v\", not \"$2\""; return 1; }
        shift 2
    done
}
timeout 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w

# 1. a new prefix
if expect ActiveWebProbeHost freesoft.page ActiveWebProbePath connecttest.txt \
          ActiveWebProbeContent "Stained Glass Connect Test" ActiveWebProbeHostV6 freesoft.page \
          ActiveWebProbePathV6 connecttest.txt ActiveWebProbeContentV6 "Stained Glass Connect Test" \
          ActiveDnsProbeHost freesoft.page ActiveDnsProbeHostV6 freesoft.page; then
    pass "a new prefix probes freesoft.page/connecttest.txt for \"Stained Glass Connect Test\" (IPv4, IPv6, DNS)"
else
    fail "a new prefix's probe values are not ours"
fi
if "$WINE" reg query "$K" 2>/dev/null | grep -qi 'msft\|microsoft'; then
    fail "a value names Microsoft: $("$WINE" reg query "$K" 2>/dev/null | tr -d '\r' | grep -i 'msft\|microsoft' | tr -s ' ' | head -3)"
else
    pass "no probe value names a Microsoft host or content"
fi

# 2. a prefix made before: Windows' values, and one host an administrator chose
for nv in "ActiveWebProbeHost www.msftconnecttest.com" "ActiveWebProbeContent Microsoft Connect Test" \
          "ActiveWebProbeHostV6 ipv6.msftconnecttest.com" "ActiveWebProbeContentV6 Microsoft Connect Test" \
          "ActiveDnsProbeContent 131.107.255.255" "ActiveDnsProbeHostV6 dns.msftncsi.com" \
          "ActiveDnsProbeContentV6 fd3e:4f5a:5b81::1" "ActiveDnsProbeHost probe.example.org"; do
    "$WINE" reg add "$K" /v "${nv%% *}" /d "${nv#* }" /f >/dev/null 2>&1
done
"$WINESERVER" -k; "$WINESERVER" -w
# the machine's nsiproxy runs with the first program asking for the network
timeout 120 "$WINE" ipconfig >/dev/null 2>&1
i=0; while [ "$(q ActiveWebProbeHost)" != freesoft.page ] && [ $i -lt 30 ]; do sleep 1; i=$((i + 1)); done
if expect ActiveWebProbeHost freesoft.page ActiveWebProbeContent "Stained Glass Connect Test" \
          ActiveWebProbeHostV6 freesoft.page ActiveWebProbeContentV6 "Stained Glass Connect Test" \
          ActiveDnsProbeContent 161.35.102.58 ActiveDnsProbeHostV6 freesoft.page ActiveDnsProbeContentV6 ""; then
    pass "a prefix made before: Windows' old values are replaced by ours"
else
    fail "a prefix made before still probes Microsoft's host"
fi
if expect ActiveDnsProbeHost probe.example.org; then
    pass "a host an administrator chose stays"
else
    fail "an administrator's own probe host was replaced"
fi
[ $RC = 0 ] && echo "GATE: PASS" || echo "GATE: FAIL"
exit $RC
