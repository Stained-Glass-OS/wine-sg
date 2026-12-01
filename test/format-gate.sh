#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# File Explorer's Format... and SHFormatDrive (patches/sg/9029, ledger i0931). A drive's menu
# had no Format..., and the Format dialog (5811) asked sg-admind for a verb it did not have.
# As Windows: Format... on a local drive; the system's own volume (C:) gets "You can't format
# this volume" and nothing is asked of sg-admind; otherwise sg-admind is asked what the volume is
# (format-check: the volume mounted at the drive's root, its size, file system, label, the file
# systems mkfs offers), the dialog offers those (FAT32 only up to 32 GB, Windows' defaults),
# warns, sends the format with the choices and shows the progress sg-admind reports.
# A stand-in sg-admind answers in the gate's own spool (SG_ADMIN_SPOOL: taken as elevated);
# the consent prompt before it (not elevated) is checked in the QA VM. Nothing is formatted.
#   WINE=/opt/wine-sg/bin/wine test/format-gate.sh
# Mutants (shell32 built with each): -DSG_MUTANT_NO_FORMAT_ITEM, -DSG_MUTANT_FORMAT_ROOT_ALLOWED,
# -DSG_MUTANT_FORMAT_NOCONFIRM.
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
T=$(mktemp -d /var/tmp/sg-format.XXXXXX); AP=
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '[ -n "$AP" ] && kill "$AP" 2>/dev/null; "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/format-probe.exe" "$HERE/format-probe.c" -lshell32 -lole32 -luuid -luser32 || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
C="$WINEPREFIX/drive_c"
cp "$T/format-probe.exe" "$C/"
# D: a drive of its own (a folder here: SG_FORMAT_TARGET stands for its root's path)
mkdir -p "$T/stick"; ln -s "$T/stick" "$WINEPREFIX/dosdevices/d:"
S="$T/spool"; mkdir -p "$S/requests" "$S/replies"
# the stand-in sg-admind: format-check answers from $T/check, format reports 50% then OK
cat > "$T/admind.sh" <<'EOS'
S=$1; T=$2
while :; do
  for r in "$S"/requests/*.req; do
    [ -f "$r" ] || continue
    id=$(basename "$r" .req); verb=$(head -1 "$r")
    cp "$r" "$T/req-$verb"; rm -f "$r"
    case "$verb" in
      format-check) { echo OK; cat "$T/check"; } > "$S/replies/.$id"; mv "$S/replies/.$id" "$S/replies/$id.rep" ;;
      format) printf 'PROGRESS 50\nFormatting...\n' > "$S/replies/$id.progress"; sleep 1.5
              printf 'OK\nFS NTFS\nLABEL Data\n' > "$S/replies/.$id"; mv "$S/replies/.$id" "$S/replies/$id.rep"; rm -f "$S/replies/$id.progress" ;;
      *) echo "FAILED Unknown request." > "$S/replies/$id.rep" ;;
    esac
  done
  sleep 0.1
done
EOS
printf 'DEVICE /dev/sdz1\nSIZE 16000000000\nFS vfat\nLABEL OLDSTICK\nREMOVABLE 1\nAVAILABLE FAT32 exFAT NTFS\n' > "$T/check"
sh "$T/admind.sh" "$S" "$T" & AP=$!
probe() { timeout -s KILL 90 env FORMAT_PROBE_CANCEL="${FORMAT_PROBE_CANCEL:-}" SG_ADMIN_SPOOL="$S" SG_FORMAT_TARGET="$T/stick" "$WINE" 'C:\format-probe.exe' "$@" 2>/dev/null | tr -d '\r'; }
field() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | tr '\n' '|'; }

# the menu: Format... on a local drive, before Send to
m=$(probe menu D)
printf '%s\n' "$m" | grep -qx 'item=Form&at...' && pass "a drive's menu has Format..." || fail "no Format... on D: ($(field "$m" item))"
# C:, the system's: Windows' answer at once, sg-admind never asked
rm -f "$T"/req-*
m=$(timeout -s KILL 90 env SG_ADMIN_SPOOL="$S" "$WINE" 'C:\format-probe.exe' invoke C 2>/dev/null | tr -d '\r')
case "$(field "$m" message)" in "You can't format this volume It contains the version of Stained Glass OS"*)
    [ ! -e "$T/req-format-check" ] && [ ! -e "$T/req-format" ] && pass "Format... on C: says \"You can't format this volume\"; sg-admind is not asked" \
        || fail "C: asked sg-admind: $(ls "$T" | grep req-)" ;;
    *) fail "Format... on C: (message '$(field "$m" message)', dialog caption '$(field "$m" caption)')" ;;
esac
# D:: the dialog from format-check's answer, the choices sent, the progress, the result
rm -f "$T"/req-*
m=$(probe format D)
[ "$(cat "$T/req-format-check" 2>/dev/null)" = "$(printf 'format-check\n%s' "$T/stick")" ] \
    && pass "format-check is asked about the drive root's Unix path" || fail "format-check request: '$(cat "$T/req-format-check" 2>/dev/null)'"
[ "$(field "$m" fs)" = "FAT32|exFAT|NTFS|" ] && [ "$(field "$m" default)" = "FAT32|" ] && [ "$(field "$m" label)" = "OLDSTICK|" ] \
    && [ "$(field "$m" capacity)" = "14.9 GB|" ] \
    && pass "the dialog: 14.9 GB, FAT32/exFAT/NTFS as offered, FAT32 by default for a 16 GB stick, its label" \
    || fail "dialog: fs '$(field "$m" fs)' default '$(field "$m" default)' label '$(field "$m" label)' capacity '$(field "$m" capacity)'"
case "$(field "$m" warning)" in "WARNING: Formatting will erase ALL data on this disk."*) pass "Start warns first, as Windows" ;; *) fail "no warning before formatting ('$(field "$m" warning)')" ;; esac
[ "$(cat "$T/req-format" 2>/dev/null)" = "$(printf 'format\n/dev/sdz1\nNTFS\nData\n1\n0')" ] \
    && pass "the format request: the volume format-check found, NTFS, the label, quick, default unit" || fail "format request: '$(cat "$T/req-format" 2>/dev/null | tr '\n' '|')'"
[ "$(field "$m" progress)" = "50|" ] && pass "the progress bar follows sg-admind's progress (50%)" || fail "progress '$(field "$m" progress)'"
[ "$(field "$m" done)" = "Format Complete.|" ] && [ "$(field "$m" ret)" = "0xffff|" ] \
    && pass "\"Format Complete.\", SHFormatDrive returns SHFMT_ID_DEFAULT" || fail "done '$(field "$m" done)' ret '$(field "$m" ret)'"
# Cancel on the warning: nothing is sent, SHFMT_CANCEL
rm -f "$T"/req-*
m=$(FORMAT_PROBE_CANCEL=1 probe format D)
[ ! -e "$T/req-format" ] && [ "$(field "$m" ret)" = "0xfffffffe|" ] && pass "Cancel on the warning: nothing formatted, SHFMT_CANCEL" \
    || fail "cancelled warning: request '$(cat "$T/req-format" 2>/dev/null | tr '\n' '|')' ret '$(field "$m" ret)'"
# a 64 GB stick without mkfs.ntfs: exFAT only (FAT32 is not offered above 32 GB), exFAT by default
printf 'DEVICE /dev/sdz1\nSIZE 64000000000\nFS exfat\nLABEL BIG\nREMOVABLE 1\nAVAILABLE FAT32 exFAT\n' > "$T/check"
m=$(probe format D)
[ "$(field "$m" fs)" = "exFAT|" ] && [ "$(field "$m" default)" = "exFAT|" ] \
    && pass "64 GB, no mkfs.ntfs: exFAT only (no FAT32 over 32 GB), by default" || fail "64G: fs '$(field "$m" fs)' default '$(field "$m" default)'"
# a fixed disk: NTFS by default
printf 'DEVICE /dev/sdy1\nSIZE 500000000000\nFS ext4\nLABEL backup\nREMOVABLE 0\nAVAILABLE FAT32 exFAT NTFS\n' > "$T/check"
m=$(probe format D)
[ "$(field "$m" default)" = "NTFS|" ] && pass "a fixed disk: NTFS by default" || fail "fixed default '$(field "$m" default)'"
# the system disk's other volumes: sg-admind says so, the dialog never opens
printf 'x\n' > "$T/check"; sed -i 's/^      format-check) .*/      format-check) echo "FAILED SYSTEM You cannot." > "$S\/replies\/.$id"; mv "$S\/replies\/.$id" "$S\/replies\/$id.rep" ;;/' "$T/admind.sh"
kill "$AP" 2>/dev/null; sh "$T/admind.sh" "$S" "$T" & AP=$!
m=$(probe format D)
case "$(field "$m" message)" in "You can't format this volume"*) [ -z "$(field "$m" caption)" ] && pass "sg-admind's SYSTEM answer: \"You can't format this volume\", no dialog" || fail "dialog opened for SYSTEM" ;;
    *) fail "SYSTEM answer: message '$(field "$m" message)' caption '$(field "$m" caption)'" ;; esac
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w 2>/dev/null
sg_kill_prefix "$WINEPREFIX"
[ $RC = 0 ] && echo "format-gate: all PASS" || echo "format-gate: FAIL"
exit $RC
