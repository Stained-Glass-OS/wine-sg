#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8925 (GitHub #46, follow-up: "Works, although they're a bit scuffed"): GitHub's
# reaction emoji in Brave were ragged at 16-20 px. Noto Color Emoji has one PNG strike (109 ppem,
# 136 px images); Skia before 2026-11-30 (Chromium, Brave, Edge, Electron) draws the image that
# GetGlyphImageData() returns scaled by ppem / pixelsPerEm with nearest-pixel sampling, so a 16 px
# emoji was every seventh pixel of the strike. DirectWrite now hands out a strike larger than the
# size asked for area-averaged down to that size (pixelsPerEm = the size), so any sampling draws it
# smoothly.
# Checks, for 7 reaction emoji at 16 and 20 ppem drawn as that Skia draws them: the mean difference
# from the ideal picture (the strike area-averaged to the same pixels) is small; at 109 and 200 ppem
# (the strike's size and above) the strike comes as the font has it.
# Needs Noto Color Emoji (fonts-noto-color-emoji, or SG_EMOJI_FONT_DIR, a folder with
# NotoColorEmoji.ttf); skips (77) without.
#   WINE=... test/dwpngscale-gate.sh
# Mutant: SG_MUTANT_DW_PNG_STRIKE_UNSCALED (dlls/dwrite/opentype.c).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=$(sg_wineserver)
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
command -v "$MINGW" >/dev/null || { echo "SKIP: no mingw"; exit 77; }
W=$(mktemp -d /var/tmp/sg-dwpngscale.XXXXXX)
fails=0
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
cleanup() { WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; sleep 1; rm -rf "$W"; }
trap cleanup EXIT
if [ -n "${SG_EMOJI_FONT_DIR:-}" ]; then
    printf '<?xml version="1.0"?>\n<fontconfig><include ignore_missing="yes">/etc/fonts/fonts.conf</include><dir>%s</dir><cachedir>%s/fc</cachedir></fontconfig>\n' \
        "$SG_EMOJI_FONT_DIR" "$W" > "$W/fonts.conf"
    export FONTCONFIG_FILE="$W/fonts.conf"
fi
fc-list 2>/dev/null | grep -qi 'Noto Color Emoji' || { echo "SKIP: no Noto Color Emoji (fonts-noto-color-emoji or SG_EMOJI_FONT_DIR)"; exit 77; }
"$MINGW" -O1 -o "$W/probe.exe" "$HERE/dwpngscale-probe.c" -ldwrite -lole32 -lwindowscodecs -luuid || { echo "FAIL build"; exit 1; }
export WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;${WINEDLLOVERRIDES:-}"
unset DISPLAY WAYLAND_DISPLAY
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$W/probe.exe" "Noto Color Emoji" 16 20 109 200 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/  /'
for ppem in 16 20; do
    n=$(grep -c "^GLYPH U+[0-9A-F]* ppem $ppem .* err " <<<"$out")
    bad=$(awk -v p="$ppem" '$1 == "GLYPH" && $4 == p && $8 == "err" && $9 + 0 > 2.5' <<<"$out" | wc -l)
    worst=$(awk -v p="$ppem" '$1 == "GLYPH" && $4 == p && $8 == "err" { if ($9 + 0 > m) m = $9 + 0 } END { print m + 0 }' <<<"$out")
    if [ "$n" -eq 7 ] && [ "$bad" -eq 0 ]; then
        pass "7 reaction emoji at $ppem ppem, drawn as Chromium draws them, are smooth (worst mean difference $worst/255)"
    else
        fail "reaction emoji at $ppem ppem: $n drawn, $bad ragged (worst mean difference $worst/255)"
    fi
done
for ppem in 109 200; do
    n=$(grep -c "^STRIKE U+[0-9A-F]* ppem $ppem data 109 136x128 " <<<"$out")
    [ "$n" -eq 7 ] && pass "at $ppem ppem the 109 ppem strike comes as the font has it" \
        || fail "at $ppem ppem: $(grep "^STRIKE U+1F44D ppem $ppem " <<<"$out")"
done
"$WINESERVER" -k 2>/dev/null

if [ "$fails" -eq 0 ]; then echo "RESULT: PASS"; exit 0; fi
echo "RESULT: FAIL ($fails)"; exit 1
