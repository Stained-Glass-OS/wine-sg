#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The rest of File Explorer Options' View and Search tabs reaching the shell
# (patches/sg/8624 shell32, 8625 explorer; ledger i1172), as Windows' File Explorer and file
# views honour them, under Xvfb:
#
#  8624 shell32
#   - "Hide empty drives" (HideDrivesWithNoMedia, on unless turned off): an
#     optical drive with no disc is not in This PC; turned off, it is
#   - "Show drive letters" (ShowDriveLettersFirst): 2 no letters, 4 first
#   - "Hide folder merge conflicts" (HideMergeConflicts, on): a folder copied
#     onto one of its name merges without asking; turned off, it asks
#   - the file view's pop-up descriptions (ShowInfoTip): a file's type, size and
#     date; a folder's contents with FolderContentsInfoTip, not without it
#   - "Use check boxes to select items" (AutoCheckSelect): the view has check
#     boxes, and ticking one selects the item
#  8625 explorer
#   - the Search tab: "Always search file names and contents" finds a file by a
#     word inside it, "Include compressed files" a name inside a ZIP, and
#     "Include system directories" off leaves C:\windows out
#   - "When typing into list view: Automatically type into the Search Box"
#   - "Show preview handlers in preview pane" off: no preview
#   - "Restore previous folder windows at logon" (PersistBrowsers): the folder
#     window open when the session ended opens at the next sign-in
#
# Mutants: SG_MUTANT_EMPTY_DRIVES_SHOWN, SG_MUTANT_DRIVE_LETTERS_FIXED (shfldr_mycomp.c),
# SG_MUTANT_MERGE_ASKS (shlfileop.c), SG_MUTANT_VIEW_OPTIONS_IGNORED (shlview.c),
# SG_MUTANT_FE_SEARCH_OPTIONS_IGNORED, SG_MUTANT_FE_TYPEAHEAD_IGNORED (fileexplorer.c),
# SG_MUTANT_FE_PREVIEW_IGNORED, SG_MUTANT_FE_PERSIST_IGNORED (startup.c).
#   WINE=/opt/wine-sg/bin/wine test/folderopts2-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${FOLDEROPTS2_DPY:-159}"
RC=0; XP=""
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for need in Xvfb "$MINGW" python3; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-folderopts2.XXXXXX); chmod 755 "$T"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$WINEPREFIX" 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"; [ "${KEEP:-0}" = 1 ] && echo "kept $T" || rm -rf "$T"
}
trap cleanup EXIT INT TERM

"$MINGW" -municode -O2 -o "$T/folderopts2-probe.exe" "$HERE/folderopts2-probe.c" -lole32 -lshell32 -lshlwapi -luuid -lcomctl32 \
    || { fail "probe did not build"; exit 1; }
DISPLAY= timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/folderopts2-probe.exe" "$C/"
reg() { "$WINE" reg add "$@" /f >/dev/null 2>&1; }
EXPL='HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer'
ADV="$EXPL\\Advanced"
reg 'HKCU\Software\Wine\Explorer' /v Desktop /d shell
reg 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x800
# an optical drive with no disc in it
ln -sfn "$T/no-such-disc" "$WINEPREFIX/dosdevices/q:"
reg 'HKLM\Software\Wine\Drives' /v 'q:' /d cdrom
mkdir -p "$C/fo/Parent/Sub" "$C/fo/Dst/Sub" "$C/fo/Find"
"$WINESERVER" -w
P() { "$WINE" 'C:\folderopts2-probe.exe' "$@" 2>/dev/null </dev/null | tr -d '\r'; }

Xvfb ":$DPY" -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY"
# a folder window open when the last session ended, and the option to restore it; the
# desktop below is a new session's first (its own XDG_SESSION_ID: the probes above may
# have started one already)
reg 'HKCU\Software\Stained Glass\Explorer\OpenWindows' /v 0000abcd /d 'C:\fo\Parent'
reg "$ADV" /v PersistBrowsers /t REG_DWORD /d 1
XDG_SESSION_ID=sg-folderopts2-gate WINEDEBUG=err+all,trace+explorer "$WINE" explorer /desktop=shell,1280x800 > "$T/desktop.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/desktop.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 4

# ---- 8624: This PC's drives  -----------------------------------------------
d=$(P drives | tr '\n' '|')
case "$d" in *"(Q:)"*) fail "Hide empty drives: the disc-less drive Q: is listed: $d" ;;
    *) pass "Hide empty drives: the optical drive with no disc is not in This PC ($d)" ;; esac
reg "$ADV" /v HideDrivesWithNoMedia /t REG_DWORD /d 0
d=$(P drives | tr '\n' '|')
case "$d" in *"(Q:)"*) pass "turned off, the empty drive is listed" ;; *) fail "HideDrivesWithNoMedia 0: no Q: in $d" ;; esac
reg "$EXPL" /v ShowDriveLettersFirst /t REG_DWORD /d 4
d=$(P drives | tr '\n' '|')
case "$d" in *"drive=(C:) "*) pass "Show drive letters first (4): $(echo "$d" | tr '|' '\n' | grep 'C:' | head -1)" ;; *) fail "letters first: $d" ;; esac
reg "$EXPL" /v ShowDriveLettersFirst /t REG_DWORD /d 2
d=$(P drives | tr '\n' '|')
case "$d" in *"(C:)"*) fail "Show drive letters off (2): $d" ;; *drive=*) pass "Show drive letters off (2): no letters ($d)" ;; *) fail "no drives: $d" ;; esac
reg "$EXPL" /v ShowDriveLettersFirst /t REG_DWORD /d 0

# ---- 8625: the folder window of the last session opens again ----------------------------------
grep -q 'restoring the folder window L"C:\\\\fo\\\\Parent"' "$T/desktop.out" && pass "Restore previous folder windows at logon: C:\\fo\\Parent opens again" \
    || fail "PersistBrowsers: $(grep -i 'restor' "$T/desktop.out" | head -2)"
"$WINE" reg query 'HKCU\Software\Stained Glass\Explorer\OpenWindows' /v 0000abcd >/dev/null 2>&1 \
    && fail "the old session's window list was not cleared" || pass "and the old session's list is cleared"

# ---- 8624: merges --------------------------------------------------------------------------------
echo a > "$C/fo/Parent/Sub/a.txt"
o=$(P merge 'C:\fo\Parent\Sub' 'C:\fo\Dst')
[ "$o" = asked=0 ] && [ -f "$C/fo/Dst/Sub/a.txt" ] && pass "Hide folder merge conflicts: the folder merged without asking" \
    || fail "merge (hidden conflicts): $o, a.txt $( [ -f "$C/fo/Dst/Sub/a.txt" ] && echo copied || echo missing)"
reg "$ADV" /v HideMergeConflicts /t REG_DWORD /d 0
o=$(P merge 'C:\fo\Parent\Sub' 'C:\fo\Dst')
[ "$o" = asked=1 ] && pass "turned off, merging a folder asks first" || fail "HideMergeConflicts 0: $o"

# ---- 8624: the file view's pop-up descriptions and check boxes -----------------------------------
echo hello > "$C/fo/Parent/note.txt"
o=$(P infotip 'C:\fo\Parent' note.txt)
case "$o" in *infotip-style=1*"tip="*"Size: "*"Date modified: "*) pass "a file's pop-up description: type, size, date ($(echo "$o" | sed -n 's/^tip=//p'))" ;;
    *) fail "file infotip: $o" ;; esac
o=$(P infotip 'C:\fo\Parent' Sub)
case "$o" in *"Files: a.txt"*) pass "a folder's pop-up description lists its files (FolderContentsInfoTip)" ;; *) fail "folder infotip: $o" ;; esac
reg "$ADV" /v FolderContentsInfoTip /t REG_DWORD /d 0
o=$(P infotip 'C:\fo\Parent' Sub)
case "$o" in *"Files:"*) fail "FolderContentsInfoTip 0, yet the folder's files: $o" ;; *"tip=Date created"*) pass "without it, only the folder's date" ;; *) fail "folder infotip off: $o" ;; esac
o=$(P checks 'C:\fo\Parent' note.txt | tr '\n' ' ')
case "$o" in *checkboxes=0*) pass "no check boxes by default" ;; *) fail "check boxes by default: $o" ;; esac
reg "$ADV" /v AutoCheckSelect /t REG_DWORD /d 1
o=$(P checks 'C:\fo\Parent' note.txt | tr '\n' ' ')
case "$o" in *checkboxes=1*selected=1*) pass "Use check boxes to select items: ticking an item selects it" ;; *) fail "AutoCheckSelect: $o" ;; esac
reg "$ADV" /v AutoCheckSelect /t REG_DWORD /d 0

# ---- 8625: the Search tab ------------------------------------------------------------------------
echo "the quarterly zebrafish report" > "$C/fo/Find/minutes.txt"
python3 -c "
import zipfile
z = zipfile.ZipFile('$C/fo/Find/bundle.zip', 'w'); z.writestr('inner/zebrafish-plan.txt', 'x'); z.close()"
fe() { WINEDEBUG=err+all,trace+explorer "$WINE" explorer "$@" >> "$T/fe.out" 2>&1 & }
: > "$T/fe.out"; fe 'C:\fo\Find'; sleep 4; P search Find zebrafish >/dev/null; sleep 4
grep -q 'search result.*minutes.txt' "$T/fe.out" && fail "names only by default, yet minutes.txt was found by its contents" \
    || pass "by default the search looks at names, not contents"
grep -q 'search result.*bundle.zip' "$T/fe.out" && fail "a name inside a ZIP was found by default" || pass "and not inside ZIP files"
reg "$EXPL\\Search\\PrimaryProperties\\UnindexedLocations" /v SearchOnly /t REG_DWORD /d 0
reg "$EXPL\\Search\\Preferences" /v ArchivedFiles /t REG_DWORD /d 1
: > "$T/fe.out"; P search 'Search Results in Find' zebrafish >/dev/null; sleep 4
grep -q 'search result.*minutes.txt' "$T/fe.out" && pass "Always search file names and contents: minutes.txt found by a word in it" \
    || fail "contents search: $(grep -c 'search result' "$T/fe.out") results"
grep -q 'search result.*bundle.zip\\\\inner\\\\zebrafish-plan.txt' "$T/fe.out" && pass "Include compressed files: a name inside bundle.zip" \
    || fail "ZIP search: $(grep 'search result' "$T/fe.out" | head -3)"
# system directories, from the drive's top
reg "$EXPL\\Search\\PrimaryProperties\\UnindexedLocations" /v SearchOnly /t REG_DWORD /d 1
reg "$EXPL\\Search\\Preferences" /v ArchivedFiles /t REG_DWORD /d 0
reg "$EXPL\\Search\\Preferences" /v SystemFolders /t REG_DWORD /d 0
: > "$T/fe.out"; fe 'C:\'; sleep 4; P search 'Local Disk (C:)' notepad.exe >/dev/null; sleep 8
grep -qi 'search result.*windows' "$T/fe.out" && fail "Include system directories off, yet C:\\windows was searched" \
    || { grep -q 'not searching the system directory' "$T/fe.out" && pass "Include system directories off: C:\\windows is left out" \
         || fail "system directories: $(grep -i 'search' "$T/fe.out" | head -3)"; }

# ---- 8625: the preview pane and its preview handlers ------------------------------------------------
mkdir -p "$C/fo/Prev1" "$C/fo/Prev2"; echo one > "$C/fo/Prev1/one.txt"; echo two > "$C/fo/Prev2/two.txt"
reg 'HKCU\Software\Stained Glass\Explorer' /v Pane /t REG_DWORD /d 2
: > "$T/fe.out"; fe '/select,C:\fo\Prev1\one.txt'; sleep 5
grep -q 'preview: text of.*one.txt' "$T/fe.out" && pass "the preview pane previews a text file" \
    || fail "preview: $(grep 'preview' "$T/fe.out" | head -2)"
reg "$ADV" /v ShowPreviewHandlers /t REG_DWORD /d 0
: > "$T/fe.out"; fe '/select,C:\fo\Prev2\two.txt'; sleep 5
grep -q 'preview: text of' "$T/fe.out" && fail "Show preview handlers off, yet a preview: $(grep 'preview' "$T/fe.out" | head -2)" \
    || { grep -q 'preview handlers are off' "$T/fe.out" && pass "Show preview handlers in preview pane off: no preview" \
         || fail "preview off: $(grep 'preview' "$T/fe.out" | head -2)"; }
reg 'HKCU\Software\Stained Glass\Explorer' /v Pane /t REG_DWORD /d 0

# ---- 8625: typing into the list goes to the search box ---------------------------------------------
reg "$ADV" /v TypeAhead /t REG_DWORD /d 0
: > "$T/fe.out"; fe 'C:\fo\Parent'; sleep 4      # (the restored window, brought forward)
P type Parent n >/dev/null; sleep 1
sb=$(P searchbox 'Search Results in Parent')     # the typed letter starts a search there
case "$sb" in *searchbox=*) ;; *) sb=$(P searchbox Parent) ;; esac
case "$sb" in searchbox=n*) pass "Automatically type into the Search Box: the typed letter is in the search box" ;;
    *) fail "TypeAhead 0: $sb $(grep -c 'typing goes' "$T/fe.out")" ;; esac
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
