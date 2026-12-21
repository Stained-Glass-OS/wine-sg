#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8943 (ledger i1664): text-presentation emoji fall back to the symbol font, black
# and white, as Windows' DirectWrite fallback gives them. Chromium asks MapCharacters with the locale
# "und-Zsym" for an emoji to be drawn as text (no selector, or U+FE0E) and "und-Zsye" for one drawn
# as emoji; ours gave both the colour emoji font, and Brave drew U+2702, U+2764, U+2600 in a page's
# Arial text in colour.
#   1. und-Zsym: U+2702, U+2764, U+2600 and U+1F600 come from Symbola (Segoe UI Symbol's stand-in)
#   2. und-Zsye: U+2764 and U+1F600 from Noto Color Emoji, as before
#   3. en-us (any other locale): U+1F600 and U+2764 U+FE0F (the red heart) from Noto Color Emoji
# Uses test/emojifallback-probe.c ("maploc LOCALE"). Needs Noto Color Emoji (fonts-noto-color-emoji,
# or SG_EMOJI_FONT_DIR, a folder with NotoColorEmoji.ttf) and Symbola (fonts-symbola); skips (77) without.
#   WINE=... test/monoemoji-gate.sh
# Mutant: SG_MUTANT_MONO_EMOJI_IN_COLOUR (dlls/dwrite/analyzer.c) fails 1.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=$(sg_wineserver)
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
command -v "$MINGW" >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
W=$(mktemp -d /var/tmp/sg-monoemoji.XXXXXX)
fails=0
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
# shellcheck disable=SC2317  # invoked via trap
cleanup() { WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; rm -rf "$W"; }
trap cleanup EXIT
trap 'exit 1' INT TERM
if [ -n "${SG_EMOJI_FONT_DIR:-}" ]; then
    printf '<?xml version="1.0"?>\n<fontconfig><include ignore_missing="yes">/etc/fonts/fonts.conf</include><dir>%s</dir><cachedir>%s/fc</cachedir></fontconfig>\n' \
        "$SG_EMOJI_FONT_DIR" "$W" > "$W/fonts.conf"
    export FONTCONFIG_FILE="$W/fonts.conf"
fi
fc-list 2>/dev/null | grep -qi 'Noto Color Emoji' || { echo "SKIP: no Noto Color Emoji (fonts-noto-color-emoji or SG_EMOJI_FONT_DIR)"; exit 77; }
fc-list 2>/dev/null | grep -qi 'Symbola' || { echo "SKIP: no Symbola (fonts-symbola)"; exit 77; }
"$MINGW" -O1 -o "$W/probe.exe" "$HERE/emojifallback-probe.c" -ldwrite -ld2d1 -lole32 -lwindowscodecs -luuid || { echo "FAIL build"; exit 1; }
export WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;$WINEDLLOVERRIDES"
unset DISPLAY
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
from() {   # LOCALE CP: the family the fallback gives CP for text in LOCALE
    timeout -s KILL 120 "$WINE" "$W/probe.exe" maploc "$1" "$2" 2>/dev/null | tr -d '\r' | sed -n "s/^MAP $2 \(.*\) [a-z,-]*, width .*/\1/p" | head -1
}
for cp in 2702 2764 2600 1F600; do
    f=$(from und-Zsym $cp)
    [ "$f" = Symbola ] && pass "und-Zsym (text presentation): U+$cp from the symbol font, $f" || fail "und-Zsym U+$cp: '${f:-none}' (want Symbola)"
done
for cp in 2764 1F600; do
    f=$(from und-Zsye $cp)
    [ "$f" = "Noto Color Emoji" ] && pass "und-Zsye (emoji presentation): U+$cp from the colour font" || fail "und-Zsye U+$cp: '${f:-none}'"
done
f=$(from en-us 1F600)
[ "$f" = "Noto Color Emoji" ] && pass "another locale: U+1F600 from the colour font, as before" || fail "en-us U+1F600: '${f:-none}'"
f=$(from en-us 2764+FE0F)
[ "$f" = "Noto Color Emoji" ] && pass "the red heart (U+2764 U+FE0F) from the colour font, as before" || fail "en-us U+2764 U+FE0F: '${f:-none}'"
"$WINESERVER" -k 2>/dev/null
if [ "$fails" -eq 0 ]; then echo "RESULT: PASS"; exit 0; fi
echo "RESULT: FAIL ($fails)"; exit 1
