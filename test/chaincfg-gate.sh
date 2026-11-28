#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# CertCreateCertificateChainEngine takes Windows 7's CERT_CHAIN_ENGINE_CONFIG (patches/sg/8552): the
# structure ends with dwExclusiveFlags, which Wine's lacked, so the size programs built with the Windows
# SDK, mingw or Rust's windows-sys pass was refused with E_INVALIDARG -- rustup-init and cargo stopped
# at their first download ("failed to initialize platform verifier: Invalid parameter"). The older sizes
# still work, a wrong size is still refused, and the exclusive root is honoured at the new size.
#   WINE=/opt/wine-sg/bin/wine test/chaincfg-gate.sh
# Mutant: SG_MUTANT_CHAIN_CONFIG_WIN7 (dlls/crypt32/chain.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null && command -v i686-w64-mingw32-gcc >/dev/null || { echo "SKIP: needs mingw"; exit 77; }
T=$(mktemp -d /var/tmp/sg-chaincfg.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$(sg_wineserver)" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
for a in x86_64 i686; do
    TMPDIR=/var/tmp $a-w64-mingw32-gcc -O2 -o "$T/probe-$a.exe" "$HERE/chaincfg-probe.c" -lcrypt32 || { fail "the $a probe did not build"; exit 1; }
done
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
C="$WINEPREFIX/drive_c"
cp "$T"/probe-*.exe "$C/"
for a in x86_64 i686; do
    out=$( (cd "$C" && timeout -s KILL 120 "$WINE" "C:\\probe-$a.exe" 2>/dev/null | tr -d '\r') )
    case $a in x86_64) s0=64 s1=80 s2=88 ;; *) s0=40 s1=48 s2=52 ;; esac
    printf '%s\n' "$out" | grep -qx "Size=$s2 1 0" && pass "$a: Windows 7's configuration ($s2 bytes) makes an engine" \
        || fail "$a: Windows 7's size refused: $(printf '%s' "$out" | tr '\n' ' ')"
    printf '%s\n' "$out" | grep -qx "Size=$s1 1 0" && printf '%s\n' "$out" | grep -qx "Size=$s0 1 0" \
        && pass "$a: the older sizes ($s0, $s1) still do" || fail "$a: older sizes: $(printf '%s' "$out" | tr '\n' ' ')"
    printf '%s\n' "$out" | grep -qx "Size=12 0 0x80070057" && pass "$a: a wrong size is refused with E_INVALIDARG" \
        || fail "$a: wrong size: $(printf '%s' "$out" | tr '\n' ' ')"
    printf '%s\n' "$out" | grep -qx "ExclusiveTrusted=1" && pass "$a: its exclusive root is the engine's trusted root" \
        || fail "$a: exclusive root: $(printf '%s' "$out" | tr '\n' ' ')"
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
