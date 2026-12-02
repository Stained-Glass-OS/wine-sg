#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A drive's Rename: its volume label (patches/sg/8314; ledger i1317). A drive's menu had no
# working Rename (This PC's SetNameOf was a stub). As Windows: a local drive can be renamed --
# File Explorer edits the label alone -- and the change is an administrator's: elevated, This
# PC's SetNameOf sends sg-admind's "label" verb the drive root's Unix path and the label (sg-admind
# finds the volume and checks the label: sg-shell test/label-check.sh); its refusal is shown.
# A stand-in sg-admind answers in the gate's own spool (SG_ADMIN_SPOOL: taken as elevated); the
# consent prompt before it (not elevated) and a real relabel are checked in the QA VM.
#   WINE=/opt/wine-sg/bin/wine test/drivelabel-gate.sh
# Mutant: SG_MUTANT_DRIVE_NO_RENAME (dlls/shell32/shlfolder.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-drivelabel.XXXXXX); AP=
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '[ -n "$AP" ] && kill "$AP" 2>/dev/null; "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/drivelabel-probe.exe" "$HERE/drivelabel-probe.c" -lshell32 -lole32 -luuid -luser32 || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
cp "$T/drivelabel-probe.exe" "$WINEPREFIX/drive_c/"
# D: a drive of its own (a folder here: SG_FORMAT_TARGET stands for its root's Unix path)
mkdir -p "$T/stick"; ln -s "$T/stick" "$WINEPREFIX/dosdevices/d:"
S="$T/spool"; mkdir -p "$S/requests" "$S/replies"
# the stand-in sg-admind: label answers OK, or refuses a label with a star as sg-admind does
cat > "$T/admind.sh" <<'EOS'
S=$1; T=$2
while :; do
  for r in "$S"/requests/*.req; do
    [ -f "$r" ] || continue
    id=$(basename "$r" .req); verb=$(head -1 "$r")
    cp "$r" "$T/req-$verb"; rm -f "$r"
    case "$verb" in
      label) if grep -q '\*' "$T/req-label"; then echo "FAILED The volume label is not valid." > "$S/replies/.$id"
             else printf 'OK\nLABEL %s\n' "$(sed -n 3p "$T/req-label")" > "$S/replies/.$id"; fi
             mv "$S/replies/.$id" "$S/replies/$id.rep" ;;
      *) echo "FAILED Unknown request." > "$S/replies/$id.rep" ;;
    esac
  done
  sleep 0.1
done
EOS
sh "$T/admind.sh" "$S" "$T" & AP=$!
probe() { timeout -s KILL 90 env SG_ADMIN_SPOOL="$S" SG_FORMAT_TARGET="$T/stick" "$WINE" 'C:\drivelabel-probe.exe' "$@" 2>/dev/null | tr -d '\r'; }

[ "$(probe attrs D)" = "can-rename=1" ] && pass "a local drive can be renamed (SFGAO_CANRENAME)" || fail "attributes: $(probe attrs D)"
[ "$(probe menu D)" = "rename=enabled" ] && pass "...its menu's Rename is enabled" || fail "menu: $(probe menu D)"
rm -f "$T"/req-*
out=$(probe set D 'Holiday Photos')
printf '%s\n' "$out" | grep -qx 'hr=0 out=1' && pass "SetNameOf: done, the drive's item given back" || fail "SetNameOf: $(printf '%s' "$out" | tr '\n' '|')"
[ "$(cat "$T/req-label" 2>/dev/null)" = "$(printf 'label\n%s\nHoliday Photos' "$T/stick")" ] \
    && pass "...sg-admind's label verb asked with the drive root's Unix path and the label" || fail "request: '$(cat "$T/req-label" 2>/dev/null | tr '\n' '|')'"
out=$(probe set D 'BAD*NAME')
printf '%s\n' "$out" | grep -q '^hr=0x8' && printf '%s\n' "$out" | grep -q '^message=The drive could not be renamed.*The volume label is not valid.' \
    && pass "a refused label: the call fails and sg-admind's reason is shown" || fail "refused: $(printf '%s' "$out" | tr '\n' '|')"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
