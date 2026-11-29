#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# WASAPI exclusive mode (patches/sg/9715).
#
# Windows lets a program take an output exclusively by default: foobar2000's and
# MusicBee's WASAPI output ask IsFormatSupported(EXCLUSIVE) for the file's own format
# and Initialize exclusively, event driven with a buffer of one period filled whole
# at each event; meanwhile another exclusive or shared stream on the device fails with
# AUDCLNT_E_DEVICE_IN_USE, in any process. Wine refused exclusive mode everywhere.
#
# On a private PipeWire with two null sinks: test/exclusive-probe.c.
#
#   WINE=/opt/wine-sg/bin/wine test/exclusive-gate.sh
# Mutants: SG_MUTANT_PULSE_EXCLUSIVE_ANY_FORMAT, SG_MUTANT_PULSE_EXCLUSIVE_NO_IN_USE (winepulse.drv
# pulse.c), SG_MUTANT_MMDEV_NO_EXCLUSIVE_EVENT (mmdevapi client.c)
# Skips (77) without PipeWire, WirePlumber, pactl, parec or mingw.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for need in pipewire wireplumber pactl parec awk "$MINGW"; do
    command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
case "$XDG_RUNTIME_DIR" in /run/user/*|'') echo "refusing: XDG_RUNTIME_DIR is '$XDG_RUNTIME_DIR'"; exit 1 ;; esac

T=$(mktemp -d /var/tmp/sg-exclusive.XXXXXX)
PIDS=""
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/prefix"
    for p in $PIDS; do kill "$p" 2>/dev/null; done
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

"$MINGW" -O1 -o "$T/exclusive-probe.exe" "$HERE/exclusive-probe.c" -lole32 -luuid -lm \
    || { echo "FAIL  probe did not build"; exit 1; }

# WirePlumber keeps programs' volumes (restore-stream) under XDG_STATE_HOME: the gate's own
export XDG_STATE_HOME="$T/state"
# --- the private sound server ---------------------------------------------------------
mkdir -p "$T/pw" "$T/wp/wireplumber.conf.d"
cat > "$T/pw/pipewire.conf" <<'EOF'
context.properties = { core.daemon = true core.name = pipewire-0 default.clock.rate = 48000
    default.clock.quantum = 1024 default.clock.min-quantum = 32 default.clock.max-quantum = 2048 }
context.spa-libs = { audio.convert.* = audioconvert/libspa-audioconvert audio.adapt = audioconvert/libspa-audioconvert
    support.* = support/libspa-support }
context.modules = [
    { name = libpipewire-module-rt args = { nice.level = -11 rt.prio = 88 } flags = [ ifexists nofail ] }
    { name = libpipewire-module-protocol-native } { name = libpipewire-module-profiler }
    { name = libpipewire-module-metadata } { name = libpipewire-module-spa-node-factory }
    { name = libpipewire-module-client-node } { name = libpipewire-module-access }
    { name = libpipewire-module-adapter } { name = libpipewire-module-link-factory }
    { name = libpipewire-module-protocol-pulse }
]
pulse.properties = { server.address = [ "unix:native" ] }
context.objects = [
    { factory = metadata args = { metadata.name = default } }
    { factory = spa-node-factory args = { factory.name = support.node.driver node.name = Dummy-Driver
        node.group = pipewire.dummy priority.driver = 20000 } }
    { factory = adapter args = { factory.name = support.null-audio-sink node.name = sgnull
        media.class = Audio/Sink object.linger = true audio.position = [ FL FR ] audio.rate = 48000
        node.driver = true priority.driver = 30000 priority.session = 3000 } }
]
EOF
cat > "$T/wp/wireplumber.conf.d/90-gate.conf" <<'EOF'
wireplumber.profiles = { main = { monitor.alsa = disabled monitor.alsa-midi = disabled monitor.bluez = disabled
    monitor.bluez.seat-monitoring = disabled monitor.v4l2 = disabled monitor.libcamera = disabled
    support.logind = disabled support.reserve-device = disabled support.portal-permissionstore = disabled } }
EOF
export PIPEWIRE_RUNTIME_DIR="$XDG_RUNTIME_DIR" PULSE_RUNTIME_PATH="$XDG_RUNTIME_DIR/pulse"
export PULSE_SERVER="unix:$XDG_RUNTIME_DIR/pulse/native" DBUS_SESSION_BUS_ADDRESS=disabled:
PIPEWIRE_CONFIG_DIR="$T/pw" pipewire > "$T/pw.log" 2>&1 & PIDS="$PIDS $!"
i=0; while [ ! -S "$XDG_RUNTIME_DIR/pipewire-0" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
WIREPLUMBER_CONFIG_DIR="$T/wp:/usr/share/wireplumber" XDG_CONFIG_HOME="$T/wpcfg" wireplumber > "$T/wp.log" 2>&1 & PIDS="$PIDS $!"
i=0; while ! pactl info >/dev/null 2>&1 && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
pactl set-default-sink sgnull 2>/dev/null
pactl list short sinks 2>/dev/null | grep -q sgnull || { echo "FAIL  the private sound server did not start"; tail -5 "$T/pw.log"; exit 1; }
pactl load-module module-null-sink sink_name=sgnull2 sink_properties=device.description=SGnull2 >/dev/null

# --- the program and the mixer ----------------------------------------------------------
export WINEPREFIX="$T/prefix" WINEDLLOVERRIDES="$WINEDLLOVERRIDES;mscoree,mshtml=" DISPLAY= WAYLAND_DISPLAY=sg-gate-no-wayland
DISPLAY= timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/exclusive-probe.exe" "$WINEPREFIX/drive_c/"
C="$WINEPREFIX/drive_c"
cat > "$C/rec.sh" <<'EOF2'
rm -f "$WINEPREFIX/drive_c/rec.done"
timeout 1.5 parec --latency-msec=20 -d @DEFAULT_MONITOR@ --format=s16le --channels=1 --rate=48000 --raw > "$WINEPREFIX/drive_c/rec.tmp" 2> "$WINEPREFIX/drive_c/rec.err"
mv "$WINEPREFIX/drive_c/rec.tmp" "$WINEPREFIX/drive_c/rec.raw"; : > "$WINEPREFIX/drive_c/rec.done"
EOF2
cat > "$C/spec.sh" <<'EOF2'
pactl list sink-inputs | grep -E 'Sample Specification|wine.audioclient' | tr '\n\t' '  ' > "$WINEPREFIX/drive_c/spec.tmp"
mv "$WINEPREFIX/drive_c/spec.tmp" "$WINEPREFIX/drive_c/spec.txt"
EOF2
# to a file: services started with the prefix keep a pipe open
(cd "$C" && WINEDEBUG=-all timeout -s KILL 180 "$WINE" exclusive-probe.exe > "$T/probe.out" 2>/dev/null)
out=$(tr -d '\r' < "$T/probe.out")
printf '%s\n' "$out" | sed 's/^/      /'
[ -s "$C/rec.err" ] && sed "s/^/      rec: /" "$C/rec.err"; ls -la "$C"/rec* 2>/dev/null | sed "s/^/      /"
check() {
    if printf '%s\n' "$out" | grep -Eq "^$1=1( |$)"; then pass "$2"
    else fail "$2 ($(printf '%s\n' "$out" | grep "^$1=" || echo none))"; fi
}
check fmt16          "IsFormatSupported(EXCLUSIVE): 16-bit 48 kHz stereo PCM, no closest match"
check fmt24          "24 bits (in 32, and packed) at 44.1 and 96 kHz"
check fmtfloat       "32-bit float"
check fmt_refused    "8-bit and a 5.1 format on a stereo device: AUDCLNT_E_UNSUPPORTED_FORMAT"
check fmt_rate       "an odd sample rate: unsupported"
check init_refused   "Initialize exclusive with an unsupported format: AUDCLNT_E_UNSUPPORTED_FORMAT"
check init_event     "Initialize exclusive, event driven: the buffer is one period"
check events         "an event each period, the whole buffer free at each"
check server_stream  "the sound server's stream has the program's format, marked exclusive"
check sounds         "and it sounds (the output's monitor)"
check in_use_excl    "a second exclusive stream on the device: AUDCLNT_E_DEVICE_IN_USE"
check in_use_shared  "a shared stream on it: AUDCLNT_E_DEVICE_IN_USE"
check in_use_process "another program's shared stream: AUDCLNT_E_DEVICE_IN_USE"
check other_free     "another output is free"
check released       "released: shared streams work again"
check init_timer     "timer driven exclusive (float)"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
