#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# An upgraded user's theme (patches/sg/comctl32/8490): Wine 12 renamed the default theme file
# themes\light\light.msstyles to themes\aero\aero.msstyles. A user whose saved theme
# (HKCU\...\ThemeManager DllName) is the old file, gone after the upgrade, gets the new one at the
# next theme load and keeps the colour scheme and size chosen; the new path is written back in the
# form it was stored (REG_EXPAND_SZ with %SystemRoot%). Also when the old file is still there, as after
# a real upgrade (the prefix update never deletes it). Without it theming went off for every
# existing user after the upgrade. test/thememigrate-probe.c (GetCurrentThemeName, IsThemeActive).
#   WINE=/opt/wine-sg/bin/wine test/thememigrate-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Also the upgrade-in-place VM gate's probe at cut-over: run it against the upgraded system's wine.
# Mutant: SG_MUTANT_NO_THEME_MIGRATION (uxtheme/system.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW missing"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-thememigrate.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/thememigrate-probe.exe" "$HERE/thememigrate-probe.c" -luxtheme || { echo "FAIL  the probe did not build"; exit 1; }
mkdir -p "$T/prefix"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
rm -f "$WINEPREFIX/dosdevices/z:"
C="$WINEPREFIX/drive_c"
cp "$T/thememigrate-probe.exe" "$C/"
RC=0
chk() { if printf '%s\n' "$out" | grep -q "$1"; then printf 'PASS  %s\n' "$2"; else printf 'FAIL  %s\n' "$2"; RC=1; fi; }
[ -f "$C/windows/resources/themes/aero/aero.msstyles" ] && echo "PASS  aero.msstyles is installed" || { echo "FAIL  no themes/aero/aero.msstyles"; RC=1; }
[ -e "$C/windows/resources/themes/light/light.msstyles" ] && { echo "FAIL  an old light.msstyles is still there (the case needs it gone)"; RC=1; }

# a user from before the upgrade: the old theme file, a colour scheme and size of their own
K='HKCU\Software\Microsoft\Windows\CurrentVersion\ThemeManager'
"$WINE" reg add "$K" /v ThemeActive /d 1 /f >/dev/null 2>&1
"$WINE" reg add "$K" /v DllName /t REG_EXPAND_SZ /d '%SystemRoot%\resources\themes\light\light.msstyles' /f >/dev/null 2>&1
"$WINE" reg add "$K" /v ColorName /d Dark /f >/dev/null 2>&1
"$WINE" reg add "$K" /v SizeName /d NormalSize /f >/dev/null 2>&1
"$WINESERVER" -w
out=$(cd "$C" && timeout -s KILL 120 "$WINE" thememigrate-probe.exe 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
chk '^active=1$' "theming is on after the upgrade"
chk '^file=.*\\themes\\aero\\aero\.msstyles$' "the theme is the renamed file"
chk '^color=Dark$' "the user's colour scheme is kept"
chk '^size=NormalSize$' "the user's size is kept"
"$WINESERVER" -w
out=$("$WINE" reg query "$K" /v DllName 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
chk 'REG_EXPAND_SZ *%SystemRoot%\\resources\\themes\\aero\\aero\.msstyles$' "the new path is saved as it was stored"
out=$("$WINE" reg query "$K" /v ColorName 2>/dev/null | tr -d '\r')
chk 'REG_SZ *Dark$' "the saved colour scheme is untouched"

# The upgrade as it really happens (QA VM, w12vm1 2026-12-22): a prefix update installs aero.msstyles
# and never deletes Wine 10's light.msstyles, so the old file is still there -- in the machine's
# shared prefix, and named by its default user hive for every account made after the upgrade too.
# The stale copy must not keep the user on Wine 10's theme. Stored as SG's prefixes store it: REG_SZ.
mkdir -p "$C/windows/resources/themes/light"
cp "$C/windows/resources/themes/aero/aero.msstyles" "$C/windows/resources/themes/light/light.msstyles"
"$WINE" reg add "$K" /v DllName /t REG_SZ /d 'C:\windows\resources\themes\light\light.msstyles' /f >/dev/null 2>&1
"$WINE" reg add "$K" /v ColorName /d RoundedDark /f >/dev/null 2>&1
"$WINESERVER" -w
out=$(cd "$C" && timeout -s KILL 120 "$WINE" thememigrate-probe.exe 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
chk '^file=.*\\themes\\aero\\aero\.msstyles$' "with the old file still there (a real upgrade), the theme is the renamed file"
chk '^color=RoundedDark$' "... and the user's colour scheme is kept"
"$WINESERVER" -w
out=$("$WINE" reg query "$K" /v DllName 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
chk 'REG_SZ *C:\\windows\\resources\\themes\\aero\\aero\.msstyles$' "... and the new path is saved as it was stored (REG_SZ)"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
