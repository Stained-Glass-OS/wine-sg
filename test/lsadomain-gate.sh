#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A computer in a workgroup, as the LSA describes it (patches/sg/8801): PolicyDnsDomainInformation and
# PolicyPrimaryDomainInformation name the workgroup and carry no domain SID, DsGetDcName finds no domain,
# and Cygwin/MSYS2 (Git Bash) see the signed-in user as a local account, not "STAINED-GLASS+alice".
# test/lsadomain-probe.c; the workgroup comes from a stand-in smb.conf (SG_SMB_CONF).
#
#   WINE=/opt/wine-sg/bin/wine test/lsadomain-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutant: SG_MUTANT_DNS_DOMAIN_SID (advapi32/lsa.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null || { echo "SKIP: needs xvfb-run"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-lsadomain.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/lsadomain-probe.exe" "$HERE/lsadomain-probe.c" -ladvapi32 -lnetapi32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/lsadomain-probe.exe" "$WINEPREFIX/drive_c/"
printf '[global]\n   workgroup = SGTESTGRP\n   server string = gate\n[share]\n   workgroup = NOTTHIS\n' > "$T/smb.conf"
cat > "$T/run.sh" <<EOS
#!/bin/sh
export SG_SMB_CONF="$T/smb.conf"
cd "$WINEPREFIX/drive_c"
timeout -s KILL 180 "$WINE" lsadomain-probe.exe 2>/dev/null </dev/null | tr -d '\r' > "$T/probe.out"
EOS
chmod +x "$T/run.sh"
timeout -s KILL 300 xvfb-run -a -s '-screen 0 1024x768x24' "$T/run.sh"
cat "$T/probe.out"
grep -qx 'RESULT: PASS' "$T/probe.out" && exit 0
exit 1
