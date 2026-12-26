#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The session's X11 hints for Linux programs (sg-common.sh SG_LINUX_APP_ENV: GDK_BACKEND=x11,
# SDL_VIDEODRIVER=x11, QT_QPA_PLATFORM=xcb) are Unix-side only (patches/sg/5946), and Java's options
# (JAVA_TOOL_OPTIONS: no assistive technology for Linux Java, 5951), and the search paths
# for Linux programs' data and settings (XDG_DATA_DIRS, XDG_CONFIG_DIRS, 9650: a Windows GTK took SG's
# /etc/xdg/gtk-3.0/settings.ini and /usr/share/icons/StainedGlass and Xournal++ crashed at start). A Windows build of
# GTK or SDL read them and found no X11: Geany said "cannot open display" and ended when started from
# Start or the desktop. With them set:
#   a Windows program does not see GDK_, GTK_, GSK_, SDL_, JAVA_TOOL_OPTIONS (a Windows Java keeps its
#   Access Bridge; nor QT_, upstream), nor XDG_DATA_DIRS / XDG_CONFIG_DIRS, nor XDG_DATA_HOME (Wine 12
#   hides every XDG_ variable, as Windows has none -- upstream 2dcd49a7c9; Wine's shell32 reads the
#   host's under its own name); MOZ_ENABLE_WAYLAND, not a toolkit's, stays
#   a Unix program a Windows child process starts (as Start's gio launch) still gets them, and one a
#   Windows program starts with CreateProcess
#   a value the Windows side sets itself reaches its Windows children
#   WINE=/opt/wine-sg/bin/wine test/toolkitenv-gate.sh
# The Unix locale (LANG, LANGUAGE, LC_*, 8362): Windows has none, and Strawberry Perl warned "Setting
# locale failed ... LANG = "C.UTF-8"" on every run (i1470); hidden from Windows programs, kept for Unix
# ones, and a LANG the Windows side sets (Git for Windows) still reaches its Windows children.
# Mutants: ntdll SG_MUTANT_TOOLKIT_ENV_VISIBLE, SG_MUTANT_UNIX_ENV_DROPPED, SG_MUTANT_JAVA_ENV_VISIBLE,
# SG_MUTANT_XDG_DIRS_VISIBLE, SG_MUTANT_LOCALE_ENV_VISIBLE.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: needs mingw"; exit 77; }
T=$(mktemp -d /var/tmp/sg-toolkitenv.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
x86_64-w64-mingw32-gcc -O1 -o "$T/probe.exe" "$HERE/toolkitenv-probe.c" || { echo "FAIL  the probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
rc=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; rc=1; }
v() { printf '%s\n' "$1" | tr -d '\r' | awk -v k="$2" '$1 == "WINENV" && $2 == k { print $3; exit }'; }
export GDK_BACKEND=x11 SDL_VIDEODRIVER=x11 GTK_THEME=Adwaita:dark GSK_RENDERER=gl QT_QPA_PLATFORM=xcb MOZ_ENABLE_WAYLAND=0
export JAVA_TOOL_OPTIONS=-Djavax.accessibility.assistive_technologies=
export XDG_DATA_DIRS=/usr/local/share:/usr/share XDG_CONFIG_DIRS=/etc/xdg XDG_DATA_HOME="$HOME/.local/share"
export LANG=C.UTF-8 LC_ALL=C.UTF-8
J=-Djavax.accessibility.assistive_technologies=
out=$(timeout 120 "$WINE" "$T/probe.exe" check 2>/dev/null)
{ [ "$(v "$out" GDK_BACKEND)" = - ] && [ "$(v "$out" SDL_VIDEODRIVER)" = - ] && [ "$(v "$out" GTK_THEME)" = - ] \
  && [ "$(v "$out" GSK_RENDERER)" = - ] && [ "$(v "$out" QT_QPA_PLATFORM)" = - ]; } \
    && pass "a Windows program does not see GDK_BACKEND, SDL_VIDEODRIVER, GTK_THEME, GSK_RENDERER, QT_QPA_PLATFORM" \
    || fail "seen by a Windows program: $(printf '%s' "$out" | tr -d '\r' | tr '\n' ' ')"
[ "$(v "$out" JAVA_TOOL_OPTIONS)" = - ] && pass "...nor JAVA_TOOL_OPTIONS (a Windows Java keeps its Access Bridge)" \
    || fail "JAVA_TOOL_OPTIONS seen by a Windows program: $(v "$out" JAVA_TOOL_OPTIONS)"
[ "$(v "$out" MOZ_ENABLE_WAYLAND)" = 0 ] && pass "...MOZ_ENABLE_WAYLAND, not a toolkit's, it does" || fail "MOZ_ENABLE_WAYLAND: $(v "$out" MOZ_ENABLE_WAYLAND)"
{ [ "$(v "$out" XDG_DATA_DIRS)" = - ] && [ "$(v "$out" XDG_CONFIG_DIRS)" = - ]; } \
    && pass "...nor XDG_DATA_DIRS, XDG_CONFIG_DIRS (a Windows GLib took them as its own search paths)" \
    || fail "seen by a Windows program: XDG_DATA_DIRS=$(v "$out" XDG_DATA_DIRS) XDG_CONFIG_DIRS=$(v "$out" XDG_CONFIG_DIRS)"
[ "$(v "$out" XDG_DATA_HOME)" = - ] && pass "...nor XDG_DATA_HOME (Windows has no XDG_ variables; upstream 12 hides them all)" \
    || fail "XDG_DATA_HOME: $(v "$out" XDG_DATA_HOME)"
{ [ "$(v "$out" LANG)" = - ] && [ "$(v "$out" LC_ALL)" = - ]; } \
    && pass "...nor the Unix locale, LANG and LC_ALL (Strawberry Perl warned 'Setting locale failed')" \
    || fail "seen by a Windows program: LANG=$(v "$out" LANG) LC_ALL=$(v "$out" LC_ALL)"
timeout 120 "$WINE" "$T/probe.exe" child "$T/unix.txt" >/dev/null 2>&1
[ "$(cat "$T/unix.txt.lang" 2>/dev/null)" = "C.UTF-8 C.UTF-8" ] \
    && pass "a Unix program a Windows child starts gets LANG and LC_ALL" \
    || fail "the Unix grandchild got locale '$(cat "$T/unix.txt.lang" 2>/dev/null)'"
[ "$(cat "$T/unix.txt.xdg" 2>/dev/null)" = "/usr/local/share:/usr/share /etc/xdg" ] \
    && pass "a Unix program a Windows child starts gets XDG_DATA_DIRS and XDG_CONFIG_DIRS" \
    || fail "the Unix grandchild got XDG dirs '$(cat "$T/unix.txt.xdg" 2>/dev/null)'"
[ "$(cat "$T/unix.txt" 2>/dev/null)" = "x11 x11 xcb $J" ] && pass "a Unix program a Windows child starts gets them (x11 x11 xcb, Java's)" \
    || fail "the Unix grandchild got '$(cat "$T/unix.txt" 2>/dev/null)' (want 'x11 x11 xcb $J')"
timeout 120 "$WINE" "$T/probe.exe" env 'C:\env.txt' >/dev/null 2>&1
{ grep -qx GDK_BACKEND=x11 "$WINEPREFIX/drive_c/env.txt" && grep -qx SDL_VIDEODRIVER=x11 "$WINEPREFIX/drive_c/env.txt" \
  && grep -qx QT_QPA_PLATFORM=xcb "$WINEPREFIX/drive_c/env.txt" && grep -qx "JAVA_TOOL_OPTIONS=$J" "$WINEPREFIX/drive_c/env.txt"; } 2>/dev/null \
    && pass "a Unix program a Windows one starts with CreateProcess gets them" \
    || fail "the Unix program's environment: $(grep -E '^(GDK|SDL|QT|JAVA)_' "$WINEPREFIX/drive_c/env.txt" 2>/dev/null | tr '\n' ' ')"
out=$(timeout 120 "$WINE" cmd /c "set SDL_VIDEODRIVER=windows&& $(printf '%s' 'Z:')$(printf '%s' "$T/probe.exe" | tr / '\\') check" 2>/dev/null)
[ "$(v "$out" SDL_VIDEODRIVER)" = windows ] && pass "a value the Windows side sets reaches its Windows children" \
    || fail "Windows-set SDL_VIDEODRIVER: $(printf '%s' "$out" | tr -d '\r' | tr '\n' ' ')"
out=$(timeout 120 "$WINE" cmd /c "set LANG=en_US.UTF-8&& $(printf '%s' 'Z:')$(printf '%s' "$T/probe.exe" | tr / '\\') check" 2>/dev/null)
[ "$(v "$out" LANG)" = en_US.UTF-8 ] && pass "a LANG the Windows side sets reaches its Windows children (Git for Windows)" \
    || fail "Windows-set LANG: $(v "$out" LANG)"
[ $rc = 0 ] && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
