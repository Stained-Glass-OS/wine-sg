#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8880 (GitHub #46, "Reaction icons on Github not visible (only has Heart
# reaction visible)"): in Brave every emoji drawn from Noto Color Emoji was invisible. Skia
# (Chromium, Brave, Edge, Electron) asks IDWriteFontFace2::IsColorFont() before it looks for a
# glyph's image (COLR layers, SVG or PNG); Wine said a font is colour only with COLR+CPAL, so
# a font of PNG strikes ('CBDT', 'sbix') or SVG glyphs was drawn as outlines, and has none. As on
# Windows, such a font is a colour font.
# Checks: Noto Color Emoji (CBDT) is a colour font for IDWriteFont2 and IDWriteFontFace2, and a
# glyph's PNG image is reached the way Skia asks for it; Symbola (outlines only) is not a colour font.
# Needs Noto Color Emoji (fonts-noto-color-emoji, or SG_EMOJI_FONT_DIR, a folder with
# NotoColorEmoji.ttf) and Symbola (fonts-symbola); skips (77) without.
#   WINE=... test/dwcolorfont-gate.sh
# Mutant: SG_MUTANT_DW_IMAGE_FONT_NOT_COLOR (dlls/dwrite/opentype.c).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=$(sg_wineserver)
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
command -v "$MINGW" >/dev/null || { echo "SKIP: no mingw"; exit 77; }
W=$(mktemp -d /var/tmp/sg-dwcolorfont.XXXXXX)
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
fc-list 2>/dev/null | grep -qi 'Symbola' || { echo "SKIP: no Symbola (fonts-symbola)"; exit 77; }
"$MINGW" -O1 -o "$W/probe.exe" "$HERE/dwcolorfont-probe.c" -ldwrite -luuid || { echo "FAIL build"; exit 1; }
export WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;${WINEDLLOVERRIDES:-}"
unset DISPLAY WAYLAND_DISPLAY
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$W/probe.exe" "Noto Color Emoji" "Symbola" 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/  /'
grep -q '^FONT Noto Color Emoji font 1 face 1 ' <<<"$out" && pass "a font of PNG strikes (Noto Color Emoji, CBDT) is a colour font" \
    || fail "Noto Color Emoji: $(grep '^FONT Noto' <<<"$out")"
png=$(sed -n 's/^SKIA Noto Color Emoji .* png \([0-9]*\)$/\1/p' <<<"$out")
[ "${png:-0}" -gt 100 ] && pass "an emoji's PNG image is reached as Skia asks for it ($png bytes)" \
    || fail "Skia's way to the emoji's image: '$(grep '^SKIA Noto' <<<"$out")'"
grep -q '^FONT Symbola font 0 face 0 ' <<<"$out" && pass "an outline font (Symbola) is no colour font" \
    || fail "Symbola: $(grep '^FONT Symbola' <<<"$out")"
"$WINESERVER" -k 2>/dev/null

if [ "$fails" -eq 0 ]; then echo "RESULT: PASS"; exit 0; fi
echo "RESULT: FAIL ($fails)"; exit 1
