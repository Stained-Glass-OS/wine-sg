#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The session's clipboard file server and the Windows clipboard keep in step (7914, first cut: text). sg-clipd
# serves the clipboard as files; the view mounts it through sg-9pfs; SG_CLIPBOARD_DIR names the directory.
#   WINE=/opt/wine-sg/bin/wine test/viewclip-gate.sh        Mutants: SG_MUTANT_CLIPBOARD_FILES_OFF, _RENDERS, _NO_TIMEOUT, _LOOKS_ONCE (win32u/clipboard.c)
# Needs sg-ns with sg-9pfs, sg-clipd (SG_CLIPD, or beside sg-ns, or on PATH) and Xvfb; skips without them.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"; WS=$(sg_wineserver)
SGNS="${SG_NS:-$(command -v sg-ns 2>/dev/null)}"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
[ -n "$SGNS" ] && [ -x "$SGNS" ] || { echo "SKIP: no sg-ns (SG_NS)"; exit 77; }
CLIPD="${SG_CLIPD:-$(dirname "$(readlink -f "$SGNS")")/sg-clipd}"; [ -x "$CLIPD" ] || CLIPD=$(command -v sg-clipd 2>/dev/null)
[ -n "$CLIPD" ] && [ -x "$CLIPD" ] || { echo "SKIP: no sg-clipd (SG_CLIPD)"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -r /dev/fuse ] && [ -w /dev/fuse ] || { echo "SKIP: no /dev/fuse"; exit 77; }
sg_gate_display || exit 77
T=$(mktemp -d /var/tmp/sg-viewclip.XXXXXX); mkdir -p "$T/clip" "$T/srv" "$T/run"; chmod 700 "$T/srv" "$T/run"
export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" SG_WINE_VIEWS=0 SG_DEFENDER_SOCKET="$T/no-defender"
export SG_NS_SOCKET="$T/run/spawn" SG_CLIPBOARD_DIR="$T/clip" SG_WINE_SERVER_MOVED=1
"$CLIPD" "$T/srv/clipboard" & CL=$!
printf 'mount 9p %s %s\n' "$T/srv/clipboard" "$T/clip" > "$T/win"
"$SGNS" -s & SRV=$!
P=$T/prefix; export WINEPREFIX="$P"
V() { "$SGNS" "$T/win" "$@"; }
trap 'V "$WS" -k 2>/dev/null; kill $SRV $CL 2>/dev/null; sg_kill_prefix "$P"; rm -rf "$T"' EXIT INT TERM
n=0; while { [ ! -S "$SG_NS_SOCKET" ] || [ ! -S "$T/srv/clipboard" ]; } && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
x86_64-w64-mingw32-gcc -O2 -w -o "$T/clip.exe" "$HERE/viewclip-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
d() { printf 'Z:%s' "$1" | tr / '\\'; }
RC=0
is() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$1', got '$2'"; RC=1; fi; }
until_is() { n=0; while [ "$($2 2>/dev/null)" != "$1" ] && [ $n -lt 40 ]; do sleep 0.25; n=$((n + 1)); done; $2 2>/dev/null; }
out=$(V cat "$T/clip/seq" 2>"$T/err") || { grep -q "not permitted" "$T/err" && { echo "SKIP: FUSE mounts are not permitted here"; exit 77; }; }
is "1" "$out" "the file server is mounted in the view"
mkdir -p "$P"; V timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
V timeout -s KILL 200 "$WINE" notepad >/dev/null 2>&1 &      # a window brings the station's clipboard manager
sleep 6
text() { V cat "$T/clip/text"; }
set_clip() { printf '%s' "$1" > "$T/in.txt"; V timeout -s KILL 30 "$WINE" "$(d "$T/clip.exe")" set "$(d "$T/in.txt")" >/dev/null 2>&1; }
winclip() { rm -f "$T/got.txt"; V timeout -s KILL 30 "$WINE" "$(d "$T/clip.exe")" get "$(d "$T/got.txt")" >/dev/null 2>&1; tr '\r' '~' < "$T/got.txt" | tr '\n' '|'; }
manager() { rm -f "$T/mgr.txt"; V timeout -s KILL 30 "$WINE" "$(d "$T/clip.exe")" manager "$(d "$T/mgr.txt")" >/dev/null 2>&1; cat "$T/mgr.txt" 2>/dev/null; }
is "answers" "$(manager)" "the station's clipboard manager is there and answers"
set_clip 'copied in a program'
is "copied in a program" "$(until_is 'copied in a program' text)" "text copied in a program is in the clipboard's text file"
s1=$(V cat "$T/clip/seq")
V sh -c "printf 'written to the file\nsecond line' > $T/clip/text"
is "written to the file~|second line" "$(until_is 'written to the file~|second line' winclip)" "text written to the file is on the clipboard, with CR LF line ends"
s2=$(V cat "$T/clip/seq"); sleep 3
is "$s2" "$(V cat "$T/clip/seq")" "nothing echoes: the content number stands still"
is "$((s1 + 1))" "$s2" "one change at the server for one write"
set_clip 'žluťoučký kůň 日本語'
is "žluťoučký kůň 日本語" "$(until_is 'žluťoučký kůň 日本語' text)" "text that is not ASCII goes through whole"
# (a probe that could not look says nothing at all, never "(none)": an empty clipboard is told from a failed probe)
is "žluťoučký kůň 日本語" "$(winclip)" "the clipboard has that text (the probe that looks works)"
V sh -c "echo clear > $T/clip/ctl"
is "(none)" "$(until_is '(none)' winclip)" "clearing the file side empties the clipboard"
# Bytes that are not UTF-8: taken with the replacement character, nothing breaks.
V sh -c "printf 'ok \\377\\376 bad' > $T/clip/text"
gothex() { rm -f "$T/got.txt"; V timeout -s KILL 30 "$WINE" "$(d "$T/clip.exe")" get "$(d "$T/got.txt")" >/dev/null 2>&1; od -An -tx1 "$T/got.txt" | tr -d ' \n'; }
is "6f6b20efbfbdefbfbd20626164" "$(until_is 6f6b20efbfbdefbfbd20626164 gothex)" "bytes that are not UTF-8 arrive as the replacement character, the rest whole"
# At the limit. The server takes 16 MiB and no more; so does Wine, whole or not at all.
winsize() { rm -f "$T/size.txt"; V timeout -s KILL 60 "$WINE" "$(d "$T/clip.exe")" size "$(d "$T/size.txt")" >/dev/null 2>&1; cat "$T/size.txt" 2>/dev/null; }
head -c 16777216 /dev/zero | tr '\0' 'x' > "$T/max.txt"
V sh -c "cat $T/max.txt > $T/clip/text"; is 0 $? "16 MiB written to the text file: the server takes it"
is "16777216" "$(until_is 16777216 winsize)" "16 MiB of text from the file is on the clipboard, whole"
V timeout -s KILL 60 "$WINE" "$(d "$T/clip.exe")" set "$(d "$T/max.txt")" >/dev/null 2>&1
textsize() { V sh -c "wc -c < $T/clip/text"; }
is "16777216" "$(until_is 16777216 textsize)" "16 MiB copied in a program is in the text file, whole"
# One byte more than the files take, copied in a program: the files say "nothing", not a part of it.
{ cat "$T/max.txt"; printf y; } > "$T/over.txt"
V timeout -s KILL 60 "$WINE" "$(d "$T/clip.exe")" set "$(d "$T/over.txt")" >/dev/null 2>&1; sleep 2
is "0" "$(until_is 0 textsize)" "one byte over the limit copied in a program: the text file is empty, not cut"
is "16777217" "$(winsize)" "...and the Windows clipboard still has all of it"
# Text that a program only promises (delayed rendering) is not asked for at every change.
set_clip 'before the promise'; until_is 'before the promise' text > /dev/null
V timeout -s KILL 30 "$WINE" "$(d "$T/clip.exe")" promise "$(d "$T/promise.txt")" >/dev/null 2>&1
is "0" "$(cat "$T/promise.txt" 2>/dev/null)" "text only promised (delayed rendering): the program is not asked to render it"
is "" "$(text)" "...and the text file says nothing meanwhile (not the text from before)"
# A file server that has stalled: the clipboard manager gives its files up, the clipboard goes on.
"$WS" -k 2>/dev/null; V "$WS" -k 2>/dev/null; sleep 2
mkdir "$T/stall"; : > "$T/stall/ctl"; mkfifo "$T/stall/seq" "$T/stall/text"
export SG_CLIPBOARD_DIR="$T/stall"
V timeout -s KILL 200 "$WINE" notepad >/dev/null 2>&1 &
sleep 12
is "answers" "$(manager)" "a stalled file server: the clipboard manager is there and answers (it gave the files up)"
t0=$(date +%s); set_clip 'while the server is stalled'
is "while the server is stalled" "$(winclip)" "a stalled file server: copy and paste between programs still work"
t1=$(date +%s); [ $((t1 - t0)) -lt 20 ] && echo "PASS  ...without waiting for it ($((t1 - t0)) s for a copy and a paste)" || { echo "FAIL  the clipboard waited $((t1 - t0)) s for the stalled server"; RC=1; }
# A clipboard directory that is not there when the clipboard manager starts and comes later (the view gets
# a file server that came up late): a manager that runs finds it, without being started again. (A plain
# directory stands in for the server here: the driver only reads and writes files.)
"$WS" -k 2>/dev/null; V "$WS" -k 2>/dev/null; sleep 2
mkdir "$T/late"; export SG_CLIPBOARD_DIR="$T/late"
V timeout -s KILL 200 "$WINE" notepad >/dev/null 2>&1 &
sleep 8
is "answers" "$(manager)" "no clipboard directory yet: the clipboard manager runs"
set_clip 'before the directory came'
: > "$T/late/ctl"; echo 1 > "$T/late/seq"; : > "$T/late/text"
sleep 8
set_clip 'after the directory came'
latetext() { cat "$T/late/text" 2>/dev/null; }
is "after the directory came" "$(until_is 'after the directory came' latetext)" "the directory comes later: the running clipboard manager finds it and writes what is copied from then on"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
