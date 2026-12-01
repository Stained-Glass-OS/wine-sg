#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The system does not claim the Visual C++ 2015-2022 redistributable (patches/sg/8622; ledger i1211).
# 9652 registered it (VisualStudio\14.0\VC\Runtimes x64/x86, v14.42.34433.00) and sg-shell's
# 41-sg-vcruntime.reg did too (v14.44.35211.00), but Wine has no MFC: installers that found the
# registration never ran Microsoft's redistributable, and TortoiseGit could not start (mfc140u.dll not
# found). Microsoft's own, installed later, registers itself and stays.
#  1. a new prefix has no Runtimes registration, in either registry view
#  2. a prefix updated from an earlier version (wineboot -u) loses the registrations it was given --
#     v14.42.34433.00 (x64, 64-bit view), v14.44.35211.00 (x64, 32-bit view) -- and keeps
#     Microsoft's: x86 v14.44.35211.00 with syswow64\mfc140u.dll there, and an x86 v14.52.37029.00
#   WINE=/opt/wine-sg/bin/wine test/vcunclaim-gate.sh
# Mutant: SG_MUTANT_VC_CLAIM_KEPT (programs/wineboot/wineboot.c): 2 fails.
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
unset DISPLAY WAYLAND_DISPLAY
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
T=$(mktemp -d /var/tmp/sg-vcunclaim.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
K='HKLM\Software\Microsoft\VisualStudio\14.0\VC\Runtimes'
ver() { "$WINE" reg query "$K\\$1" /v Version /reg:$2 2>/dev/null | tr -d '\r' | sed -n 's/.*REG_SZ *//p'; }
put() { "$WINE" reg add "$K\\$1" /v Installed /t REG_DWORD /d 1 /reg:$2 /f >/dev/null 2>&1
        "$WINE" reg add "$K\\$1" /v Version /d "$3" /reg:$2 /f >/dev/null 2>&1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
r="x64/64 '$(ver x64 64)' x64/32 '$(ver x64 32)' x86/32 '$(ver x86 32)' x86/64 '$(ver x86 64)'"
[ "$r" = "x64/64 '' x64/32 '' x86/32 '' x86/64 ''" ] && pass "a new prefix does not claim the redistributable (no Runtimes keys)" || fail "new prefix: $r"
put x64 64 v14.42.34433.00; put x64 32 v14.44.35211.00
put x86 32 v14.44.35211.00; put x86 64 v14.52.37029.00
echo mfc > "$WINEPREFIX/drive_c/windows/syswow64/mfc140u.dll"
"$WINESERVER" -w
timeout -s KILL 300 "$WINE" wineboot -u >/dev/null 2>&1
"$WINESERVER" -w
[ -z "$(ver x64 64)" ] && [ -z "$(ver x64 32)" ] && pass "updated, the registrations earlier versions gave it are gone (x64, both views)" \
    || fail "after the update: x64/64 '$(ver x64 64)' x64/32 '$(ver x64 32)'"
[ "$(ver x86 32)" = v14.44.35211.00 ] && [ "$(ver x86 64)" = v14.52.37029.00 ] \
    && pass "Microsoft's stay: one with its MFC in syswow64, and another version" || fail "x86/32 '$(ver x86 32)' x86/64 '$(ver x86 64)'"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
