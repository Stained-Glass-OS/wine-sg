#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A program may close the event it gave IAudioClient::SetEventHandle while its stream lives
# (patches/sg/8761; ledger i0857): Windows' audio engine signals its own reference. The stream
# signalled the program's closed handle, and with strict handle checks (Chrome's sandboxed audio
# service) that raised STATUS_INVALID_HANDLE inside the stream's timer loop: the audio service
# crashed when it closed an idle stream, and a paused video never played on (time frozen).
#
# On a private PipeWire, test/audioevent-probe.c with ProcessStrictHandleCheckPolicy on:
#  closed: event handle closed after SetEventHandle, stream played and released: the program runs on (3 runs)
#  reused: the closed handle's value given to a new event of the program's: that event is never
#          signalled by the stream (it was, each period: the program's other object)
#  kept:   the program's own handle is still signalled each period
#
#   WINE=/opt/wine-sg/bin/wine test/audioevent-gate.sh
# Mutant: SG_MUTANT_AUDIO_EVENT_NOT_DUPLICATED (mmdevapi client.c)
# Skips (77) without PipeWire, WirePlumber, pactl or mingw.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for need in pipewire wireplumber pactl awk "$MINGW"; do
    command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
case "$XDG_RUNTIME_DIR" in /run/user/*|'') echo "refusing: XDG_RUNTIME_DIR is '$XDG_RUNTIME_DIR'"; exit 1 ;; esac

T=$(mktemp -d /var/tmp/sg-audioevent.XXXXXX)
PIDS=""
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/prefix"
    for p in $PIDS; do kill "$p" 2>/dev/null; done
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

"$MINGW" -O1 -o "$T/audioevent-probe.exe" "$HERE/audioevent-probe.c" -lole32 -luuid \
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
cp "$T/audioevent-probe.exe" "$WINEPREFIX/drive_c/"
C="$WINEPREFIX/drive_c"
ok=0; outs=""
for i in 1 2 3; do
    (cd "$C" && WINEDEBUG=-all timeout -s KILL 30 "$WINE" audioevent-probe.exe closed > "$T/probe.out" 2>/dev/null)
    grep -q '^DONE closed' "$T/probe.out" && ok=$((ok + 1)) || outs="$outs [$(tr -d '\r' < "$T/probe.out" | tr '\n' ' ')]"
done
grep -q NOSTRICT "$T/probe.out" && fail "strict handle checks could not be turned on"
[ $ok = 3 ] && pass "a program that closed its stream's event runs on after the stream (strict handle checks; 3 runs)" \
    || fail "the program died after closing its stream's event: $((3 - ok)) of 3$outs"
(cd "$C" && WINEDEBUG=-all timeout -s KILL 30 "$WINE" audioevent-probe.exe reused > "$T/probe.out" 2>/dev/null)
o=$(tr -d '\r' < "$T/probe.out")
case "$o" in *"REUSED 1"*"OTHER 0"*"DONE reused"*) pass "the closed handle's value, now another event of the program's: the stream does not signal it" ;;
    *"REUSED 0"*) fail "the probe's new event did not get the closed handle's value (cannot tell): $(echo $o)" ;;
    *) fail "the stream signalled the program's other event (the closed handle's value): $(echo $o)" ;; esac
(cd "$C" && WINEDEBUG=-all timeout -s KILL 30 "$WINE" audioevent-probe.exe kept > "$T/probe.out" 2>/dev/null)
n=$(tr -d '\r' < "$T/probe.out" | sed -n 's/^SIGNALS //p')
[ "${n:-0}" -ge 10 ] && grep -q '^DONE kept' "$T/probe.out" && pass "a program's own event handle is signalled each period ($n in 5 s)" \
    || fail "the event was not signalled: $(tr -d '\r' < "$T/probe.out" | tr '\n' ' ')"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
