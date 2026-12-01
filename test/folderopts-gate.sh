#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# File Explorer Options reaching the shell (patches/sg/8650, 8651), under Xvfb:
#
#  8650 shell32
#   - SHGetSetSettings keeps SHELLSTATE in ShellState and the Advanced values
#     beside it: single-click (fDoubleClickInWebView cleared) is saved and read
#     back; a fresh profile, and a ShellState written before (version 0, by the
#     Recycle Bin's Properties), is double-click; set-view writes Hidden 1,
#     HideFileExt 0, ShowStatusBar 0
#   - SHGetSettings: no HideFileExt shows extensions (as the folders name
#     files), HideFileExt 1 hides them (it read the other way round)
#   - single-click: one click on a folder in a program's own file view (an
#     ExplorerBrowser, as file dialogs use) opens it; with double-click it does not
#   - rundll32 shell32.dll,Options_RunDLL 7 runs the Control Panel's File
#     Explorer Options on its View tab (control.exe /folderoptions 7); an applet
#     Wine lacks (Control_RunDLL mmsys.cpl,,2) is handed to the Control Panel
#  8651 explorer
#   - "Open each folder in its own window": a folder opened from the view gets a
#     window of its own, the first stays where it was
#   - "Show all folders": the navigation pane has the desktop's namespace;
#     "Expand to open folder": the branches down to the open folder open
#   - "Show status bar" off hides it, and an open window follows the
#     WM_SETTINGCHANGE "ShellState" File Explorer Options sends
#   - "Open File Explorer to: Quick access" (LaunchTo 2)
#
# Mutants: SG_MUTANT_SHELLSTATE_SINGLECLICK_DEFAULT, SG_MUTANT_VIEW_DOUBLECLICK_ALWAYS
# (shell32), SG_MUTANT_FE_NEWWINDOW_IGNORED, SG_MUTANT_FE_NAVPANE_ALL_IGNORED,
# SG_MUTANT_FE_EXPAND_IGNORED, SG_MUTANT_FE_SHELLSTATE_IGNORED (explorer).
#   WINE=/opt/wine-sg/bin/wine test/folderopts-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${FOLDEROPTS_DPY:-157}"
RC=0; XP=""
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for need in Xvfb "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-folderopts.XXXXXX); chmod 755 "$T"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$WINEPREFIX" 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"; [ "${KEEP:-0}" = 1 ] && echo "kept $T" || rm -rf "$T"
}
trap cleanup EXIT INT TERM

"$MINGW" -municode -O2 -o "$T/folderopts-probe.exe" "$HERE/folderopts-probe.c" -lole32 -lshell32 -luuid -lcomctl32 \
    || { fail "probe did not build"; exit 1; }
DISPLAY= timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/folderopts-probe.exe" "$C/"
cp "$T/folderopts-probe.exe" "$C/standin.exe"
reg() { "$WINE" reg add "$@" /f >/dev/null 2>&1; }
regq() { "$WINE" reg query "$1" /v "$2" 2>/dev/null | tr -d '\r' | awk -v v="$2" '$1 == v { $1 = ""; $2 = ""; sub(/^ +/, ""); print }'; }
EXPL='HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer'
ADV="$EXPL\\Advanced"
reg 'HKCU\Software\Wine\Explorer' /v Desktop /d shell
reg 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x800
"$WINESERVER" -w
Xvfb ":$DPY" -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY"
P() { "$WINE" 'C:\folderopts-probe.exe' "$@" 2>/dev/null </dev/null | tr -d '\r'; }
WINEDEBUG=err+all,trace+explorer "$WINE" explorer /desktop=shell,1280x800 > "$T/desktop.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/desktop.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 1

# ---- 8650: SHGetSetSettings -----------------------------------------------------------------------
g=$(P get)
case "$g" in *dblclick=1*flagstate=1/1/0*) pass "a fresh profile: double-click, extensions shown with no HideFileExt ($g)" ;;
    *) fail "fresh profile: $g" ;; esac
reg "$ADV" /v HideFileExt /t REG_DWORD /d 1
case "$(P get)" in *ext=0*) pass "HideFileExt 1: SHGetSettings says extensions are hidden" ;; *) fail "HideFileExt 1: $(P get)" ;; esac
# a ShellState of before (size 36, version 0): the Recycle Bin's confirmation alone
reg "$EXPL" /v ShellState /t REG_BINARY /d 240000000000000000000000000000000000000000000000000000000000000000000000
case "$(P get)" in *dblclick=1*) pass "a ShellState written before 8650 (version 0) is double-click" ;; *) fail "old ShellState: $(P get)" ;; esac
P set single
case "$(P get)" in *dblclick=0*flagstate=0/*) pass "SHGetSetSettings saves single-click and reads it back ($(regq "$EXPL" ShellState | cut -c1-20)...)" ;;
    *) fail "single-click not kept: $(P get) ShellState $(regq "$EXPL" ShellState)" ;; esac
P set-view
[ "$(regq "$ADV" Hidden)" = 0x1 ] && [ "$(regq "$ADV" HideFileExt)" = 0x0 ] && [ "$(regq "$ADV" ShowStatusBar)" = 0x0 ] \
    && pass "SHGetSetSettings writes the Advanced values: Hidden 1, HideFileExt 0, ShowStatusBar 0" \
    || fail "Advanced: Hidden $(regq "$ADV" Hidden) HideFileExt $(regq "$ADV" HideFileExt) ShowStatusBar $(regq "$ADV" ShowStatusBar)"
case "$(P get)" in *dblclick=0*ext=1*hidden=1*statusbar=0*) pass "and reads them back" ;; *) fail "read back: $(P get)" ;; esac
reg "$ADV" /v ShowStatusBar /t REG_DWORD /d 1

# ---- 8650: single-click in a file view ----------------------------------------------------------
mkdir -p "$C/fo/Parent/Sub/Deep"
w=$(P click 'C:\fo\Parent' Sub)
case "$w" in *where=C:\\fo\\Parent\\Sub*) pass "single-click: one click on a folder in a program's file view opens it" ;;
    *) fail "single-click: $w" ;; esac
P set double
w=$(P click 'C:\fo\Parent' Sub)
case "$w" in *where=C:\\fo\\Parent) pass "double-click: one click only selects ($w)" ;; *) fail "double-click: $w" ;; esac

# ---- 8650: Options_RunDLL and applets Wine lacks -------------------------------------------------
reg 'HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\control.exe' /ve /d 'C:\standin.exe'
: > "$C/standin.log"
"$WINE" rundll32 shell32.dll,Options_RunDLL 7 >/dev/null 2>&1; sleep 2
grep -q 'cmdline=.*/folderoptions 7' "$C/standin.log" && pass "Options_RunDLL 7: the Control Panel's File Explorer Options, View tab" \
    || fail "Options_RunDLL: $(tr -d '\r' < "$C/standin.log")"
: > "$C/standin.log"
"$WINE" rundll32 shell32.dll,Control_RunDLL mmsys.cpl,,2 >/dev/null 2>&1; sleep 2
grep -q 'cmdline=.*mmsys.cpl,,2' "$C/standin.log" && pass "Control_RunDLL mmsys.cpl,,2 is handed to the Control Panel" \
    || fail "Control_RunDLL mmsys.cpl: $(tr -d '\r' < "$C/standin.log")"
"$WINE" reg delete 'HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\control.exe' /f >/dev/null 2>&1

# ---- 8651: File Explorer -------------------------------------------------------------------------
fe() { WINEDEBUG=err+all,trace+explorer "$WINE" explorer "$@" >> "$T/fe.out" 2>&1 & }
closeall() { "$WINESERVER" -k 2>/dev/null; sleep 2   # (not sg_kill_prefix: it would take Xvfb too)
             WINEDEBUG=err+all,trace+explorer "$WINE" explorer /desktop=shell,1280x800 >> "$T/desktop.out" 2>&1 & sleep 3; }
# own window: CABINETSTATE (cLength 12, version 2, fNewWindowMode bit 5)
reg "$EXPL\\CabinetState" /v Settings /t REG_BINARY /d 0c0002002000000060000000
fe 'C:\fo\Parent'
P windows | grep -q '^title=Parent$' || sleep 3
sleep 2
P enter Parent >/dev/null; sleep 4
wl=$(P windows | tr '\n' ' ')
case "$wl" in *title=Sub*) case "$wl" in *title=Parent*) pass "Open each folder in its own window: Sub opened in a new window, Parent stays ($wl)" ;;
                                      *) fail "own window: Parent went away: $wl" ;; esac ;;
              *) fail "own window: no Sub window: $wl" ;; esac
"$WINE" reg delete "$EXPL\\CabinetState" /v Settings /f >/dev/null 2>&1
closeall
: > "$T/fe.out"
fe 'C:\fo\Parent'; sleep 4
P enter Parent >/dev/null; sleep 3
wl=$(P windows | tr '\n' ' ')
case "$wl" in *title=Parent*) fail "same window: Parent still open beside Sub: $wl" ;; *title=Sub*) pass "Open each folder in the same window: Sub replaced Parent" ;;
              *) fail "same window: $wl" ;; esac
closeall

# navigation pane
: > "$T/fe.out"
reg "$ADV" /v NavPaneShowAllFolders /t REG_DWORD /d 1
reg "$ADV" /v NavPaneExpandToCurrentFolder /t REG_DWORD /d 1
fe 'C:\fo\Parent\Sub\Deep'; sleep 5
grep -q 'navigation pane: all folders' "$T/fe.out" && pass "Show all folders: the navigation pane has the desktop's namespace" \
    || fail "Show all folders: $(grep -i 'navigation' "$T/fe.out" | head -3)"
grep -q 'navigation pane: expanded to the open folder' "$T/fe.out" && pass "Expand to open folder: the branches down to Deep opened" \
    || fail "Expand to open folder: $(grep -i 'navigation' "$T/fe.out" | head -3)"
closeall

# status bar, live
: > "$T/fe.out"
reg "$ADV" /v NavPaneShowAllFolders /t REG_DWORD /d 0
fe 'C:\fo\Parent'; sleep 4
s1=$(P status Parent)
reg "$ADV" /v ShowStatusBar /t REG_DWORD /d 0
P announce
sleep 1
s2=$(P status Parent)
[ "$s1" = status=shown ] && [ "$s2" = status=hidden ] && pass "Show status bar off: an open window hides it on WM_SETTINGCHANGE ShellState" \
    || fail "status bar: before '$s1', after '$s2'"
closeall

# Open File Explorer to: Quick access
reg "$ADV" /v LaunchTo /t REG_DWORD /d 2
fe; sleep 4
P windows | grep -q '^title=Quick access$' && pass "Open File Explorer to: Quick access (LaunchTo 2)" || fail "LaunchTo 2: $(P windows | tr '\n' ' ')"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
