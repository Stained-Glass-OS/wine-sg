#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Other programs' sound is lowered while a communications stream is open (patches/sg/9717).
#
# Windows lowers every other session's sound while a communications stream is open (a
# call: a stream on the device GetDefaultAudioEndpoint(eCommunications) gives, or one
# whose IAudioClient2 category is AudioCategory_Communications), by the person's choice
# in Sound > Communications (HKCU\Software\Microsoft\Multimedia\Audio
# UserDuckingPreference: 0 mute, 1 -80% (default), 2 -50%, 3 nothing); a session that
# called SetDuckingPreference(TRUE) stays. The Communications tab was stored but nothing
# read it (ledger i1173).
#
# On a private PipeWire (null sink): test/ducking-probe.c plays a tone in one process and
# opens a silent communications stream in another; the sink's monitor is measured before,
# during and after the call.
#
#   WINE=/opt/wine-sg/bin/wine test/ducking-gate.sh
# Mutants: SG_MUTANT_PULSE_NO_DUCK (winepulse.drv pulse.c), SG_MUTANT_MMDEV_NO_COMM_ROLE
# (mmdevapi devenum.c), SG_MUTANT_MMDEV_NO_DUCK_LEVEL (mmdevapi client.c)
# Skips (77) without PipeWire, WirePlumber, pactl, parec or mingw.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for need in pipewire wireplumber pactl parec python3 awk "$MINGW"; do
    command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
case "$XDG_RUNTIME_DIR" in /run/user/*|'') echo "refusing: XDG_RUNTIME_DIR is '$XDG_RUNTIME_DIR'"; exit 1 ;; esac

T=$(mktemp -d /var/tmp/sg-ducking.XXXXXX)
PIDS=""
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/prefix"
    for p in $PIDS; do kill "$p" 2>/dev/null; done
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

"$MINGW" -O1 -o "$T/ducking-probe.exe" "$HERE/ducking-probe.c" -lole32 -luuid -lm \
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
cp "$T/ducking-probe.exe" "$WINEPREFIX/drive_c/"
C="$WINEPREFIX/drive_c"
measure() {
    timeout 1.5 parec --latency-msec=20 -d sgnull.monitor --format=s16le --channels=1 --rate=48000 --raw 2>/dev/null |
        python3 -c 'import sys, struct, math
b = sys.stdin.buffer.read(); n = len(b) // 2
s = struct.unpack("<%dh" % n, b[:2 * n]) if n else ()
print("%.4f" % (math.sqrt(sum(x * x for x in s) / n) / 32768 if n else 0))'
}
wait_playing() { i=0; while ! grep -q playing "$1" 2>/dev/null && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done; }
# scenario NAME PREF(-: none) MUSICOPT CALLMODE: sets base, during, after
scenario() {
    if [ "$2" = - ]; then "$WINE" reg delete 'HKCU\Software\Microsoft\Multimedia\Audio' /v UserDuckingPreference /f >/dev/null 2>&1
    else "$WINE" reg add 'HKCU\Software\Microsoft\Multimedia\Audio' /v UserDuckingPreference /t REG_DWORD /d "$2" /f >/dev/null 2>&1; fi
    (cd "$C" && WINEDEBUG=-all timeout -s KILL 60 "$WINE" ducking-probe.exe music 16 $3 > "$T/music-$1.out" 2>/dev/null) & MP=$!
    wait_playing "$T/music-$1.out"; sleep 1.5
    base=$(measure)
    (cd "$C" && WINEDEBUG=-all timeout -s KILL 60 "$WINE" ducking-probe.exe call 5 $4 > "$T/call-$1.out" 2>/dev/null) & CP=$!
    wait_playing "$T/call-$1.out"; sleep 1.5
    during=$(measure)
    wait $CP; sleep 1.5
    after=$(measure)
    wait $MP
    echo "      $1: base $base, during the call $during, after $after ($(cat "$T/music-$1.out" "$T/call-$1.out" | tr -d '\r' | grep -v playing | tr '\n' ' '))"
}
ratio() { python3 -c "import sys; b=float(sys.argv[1]); print('%.3f' % (float(sys.argv[2]) / b if b > 0.01 else -1))" "$1" "$2"; }
inrange() { python3 -c "import sys; v=float(sys.argv[1]); sys.exit(0 if float(sys.argv[2]) <= v <= float(sys.argv[3]) else 1)" "$@"; }

scenario role - "" role
r=$(ratio "$base" "$during"); ra=$(ratio "$base" "$after")
inrange "$r" 0.12 0.30 && pass "a call on the communications device lowers the other program by 80% (the default; $r)" || fail "communications device, default: ratio $r (want ~0.2)"
inrange "$ra" 0.85 1.15 && pass "and its sound comes back when the call ends ($ra)" || fail "after the call: ratio $ra (want ~1)"
m=$(tr -d '\r' < "$T/music-role.out" | grep -E '^(duck|unduck)' | tr '\n' ' ')
[ "$m" = "duck 1 unduck " ] && pass "the other program's duck notification sink is told: duck 1, then unduck" || fail "duck notifications: '$m' (want 'duck 1 unduck ')"
scenario category - "" category
r=$(ratio "$base" "$during")
inrange "$r" 0.12 0.30 && pass "a stream of category Communications lowers it too ($r)" || fail "category: ratio $r (want ~0.2)"
scenario half 2 "" role
r=$(ratio "$base" "$during")
inrange "$r" 0.40 0.62 && pass "'Reduce by 50%' ($r)" || fail "pref 2: ratio $r (want ~0.5)"
scenario mute 0 "" role
inrange "$during" 0 0.01 && pass "'Mute all other sounds' (rms $during)" || fail "pref 0: rms $during during the call (want silence)"
scenario nothing 3 "" role
r=$(ratio "$base" "$during")
inrange "$r" 0.85 1.15 && pass "'Do nothing' ($r)" || fail "pref 3: ratio $r (want ~1)"
scenario optout - optout role
r=$(ratio "$base" "$during")
inrange "$r" 0.85 1.15 && pass "a session that opted out (SetDuckingPreference(TRUE)) stays ($r)" || fail "opt-out: ratio $r (want ~1)"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
