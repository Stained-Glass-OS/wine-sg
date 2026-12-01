#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The sound scheme reaching Windows programs' system sounds (patches/sg/8652), as
# Control Panel > Sound > Sounds sets it:
#   - PlaySound(alias) plays the user's choice, the event's .Current under
#     HKCU\AppEvents\Schemes\Apps\.Default (Wine took .Default first), with
#     environment strings expanded (%SystemRoot%\Media\...)
#   - an event set to (None) -- an empty .Current -- plays nothing and succeeds
#   - an event the user never set plays the machine's scheme
#     (HKLM\Software\Stained Glass\AppEvents, sg-shell's defaults)
#   - MessageBeep(MB_ICONEXCLAMATION) plays SystemExclamation (it was only the X bell)
#   - a message box plays its icon's sound (Critical Stop for MB_ICONHAND)
# Found with winmm's trace (no sound card needed).
# Mutants: SG_MUTANT_PLAYSOUND_NO_MACHINE_SCHEME (winmm), SG_MUTANT_MESSAGEBEEP_BELL,
# SG_MUTANT_MSGBOX_SILENT (user32).
#   WINE=/opt/wine-sg/bin/wine test/soundscheme-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${SOUNDSCHEME_DPY:-158}"
RC=0; XP=""
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for need in Xvfb "$MINGW" python3; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-soundscheme.XXXXXX); chmod 755 "$T"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() {
    "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX" 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"; rm -rf "$T"
}
trap cleanup EXIT INT TERM
"$MINGW" -municode -O2 -o "$T/soundscheme-probe.exe" "$HERE/soundscheme-probe.c" -lwinmm || { fail "probe did not build"; exit 1; }
DISPLAY= timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
mkdir -p "$C/windows/Media"
for f in mine.wav scheme.wav expanded.wav machine.wav excl.wav hand.wav; do
    python3 -c "
import wave
w=wave.open('$C/windows/Media/$f','wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000); w.writeframes(b'\0\0'*800); w.close()"
done
reg() { "$WINE" reg add "$@" /f >/dev/null 2>&1; }
A='HKCU\AppEvents\Schemes\Apps\.Default'
reg "$A\\SystemAsterisk\\.Current" /ve /d 'C:\windows\Media\mine.wav'
reg "$A\\SystemAsterisk\\.Default" /ve /d 'C:\windows\Media\scheme.wav'
reg "$A\\SystemQuestion\\.Current" /ve /t REG_EXPAND_SZ /d '%SystemRoot%\Media\expanded.wav'
reg "$A\\SystemNotification\\.Current" /ve /d ''
reg 'HKLM\Software\Stained Glass\AppEvents\Schemes\Apps\.Default\MailBeep' /ve /d 'C:\windows\Media\machine.wav'
reg "$A\\SystemExclamation\\.Current" /ve /d 'C:\windows\Media\excl.wav'
reg "$A\\SystemHand\\.Current" /ve /d 'C:\windows\Media\hand.wav'
"$WINESERVER" -w
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY"
P() { WINEDEBUG=trace+winmm "$WINE" "$T/soundscheme-probe.exe" "$@" 2>"$T/trace" </dev/null | tr -d '\r'; }
tr_has() { grep -q "$1" "$T/trace"; }

P play SystemAsterisk >/dev/null
tr_has 'L"SystemAsterisk": L"C:\\\\windows\\\\Media\\\\mine.wav"' && pass "PlaySound plays the user's choice (.Current), not the scheme's .Default" \
    || fail ".Current: $(grep -i 'SystemAsterisk' "$T/trace" | head -3)"
P play SystemQuestion >/dev/null
tr_has 'L"C:\\\\windows\\\\Media\\\\expanded.wav"' && pass "environment strings in .Current are expanded (%SystemRoot%\\Media)" \
    || fail "expansion: $(grep -i 'SystemQuestion' "$T/trace" | head -3)"
o=$(P play SystemNotification)
[ "$o" = play=1 ] && tr_has '(None) in the scheme' && pass "an event set to (None) plays nothing and succeeds" \
    || fail "(None): '$o' $(grep -i 'SystemNotification' "$T/trace" | head -2)"
P play MailBeep >/dev/null
tr_has "the machine's scheme" && tr_has 'machine.wav' && pass "an event the user never set plays the machine's scheme" \
    || fail "machine scheme: $(grep -i 'MailBeep' "$T/trace" | head -3)"
P beep 30 >/dev/null
tr_has 'excl.wav' && pass "MessageBeep(MB_ICONEXCLAMATION) plays the scheme's Exclamation" \
    || fail "MessageBeep: $(grep -ci 'Exclamation' "$T/trace") lines"
o=$(P msgbox 10)
case "$o" in msgbox=1) ;; *) fail "the message box did not close: $o" ;; esac
tr_has 'hand.wav' && pass "a message box with MB_ICONHAND plays Critical Stop" || fail "message box sound: $(grep -ci 'SystemHand' "$T/trace") lines"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
