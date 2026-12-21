#!/bin/bash
# measure-n64.sh - achieved-FPS harness for the bundled RetroArch/N64 core.
#
# Runs ON the LibreELEC box. Reproduces the launch.sh environment exactly
# (HOME unset, which is what makes RetroArch resolve the literal "~" config
# subtree rather than /storage/.config), stops Kodi once, then runs the core
# twice with RetroArch's own --max-frames budget and derives the sustained
# frame rate from the slope between the two runs. The slope cancels the
# fixed content-load cost, so the number is the emulator's real speed.
#
# Usage: measure-n64.sh [core] [rom]
#
# Optional environment:
#   STATE=/path/to/file.state   resume from a save state instead of the title
#                               screen, so a specific scene can be measured.
#                               The state is staged as <rom basename>.state.
set -u

RUNTIME=/storage/retroarch
CORE="${1:-mupen64plus_next}"
ROM_SRC="${2:-/storage/.kodi/userdata/addon_data/plugin.program.iagl/game_cache/Nintendo 64/Super Mario 64 (USA).z64}"

FPS_TARGET=58
FRAMES_A=600
FRAMES_B=1800
RUN_CAP_S=240
LOG=/tmp/measure-n64.log
CLOCKS=/tmp/measure-n64.clocks
CPUT=/tmp/measure-n64.cput
# Derive the staging extension from the source ROM: Dolphin recognises its
# content by file extension, so an RVZ staged as .z64 fails to boot.
ROM="/tmp/measure_rom.${ROM_SRC##*.}"
STATE_DIR=/tmp/measure_states
APPEND_CFG=/tmp/measure-append.cfg

# RetroArch resolves save-state paths per core subdirectory, so stage the state
# both at the root and inside <core>/ to be safe. When resuming from a state the
# rom is staged under the basename the state was saved with: RetroArch matches a
# state to its content by name, and that name comes from launch.sh's renaming.
APPEND=""
STATE_USED="no"
# RetroArch persists its settings on exit (config_save_on_exit=true on this
# box), which would leak measurement overrides into the device config.
printf 'config_save_on_exit = "false"\n' >"$APPEND_CFG"
if [ -n "${STATE:-}" ]; then
    [ -f "$STATE" ] || { echo "state missing: $STATE" >&2; exit 2; }
    base=$(basename "$STATE"); base="${base%.state}"
    ROM="/tmp/$base.z64"
    rm -rf "$STATE_DIR"; mkdir -p "$STATE_DIR/$CORE"
    cp -f "$STATE" "$STATE_DIR/$base.state"
    cp -f "$STATE" "$STATE_DIR/$CORE/$base.state"
    cat >>"$APPEND_CFG" <<EOF
savestate_auto_load = "true"
savestate_directory = "$STATE_DIR"
EOF
    APPEND="--appendconfig $APPEND_CFG"
    STATE_USED="$STATE"
fi

SHOT_OPTS=""
if [ -n "${SHOT:-}" ]; then
    SHOT_OPTS="--max-frames-ss --max-frames-ss-path=$SHOT"
fi

[ -f "$ROM_SRC" ] || { echo "rom missing: $ROM_SRC" >&2; exit 2; }
cp -f "$ROM_SRC" "$ROM" || { echo "failed to stage rom" >&2; exit 2; }

systemctl stop kodi
sleep 3   # launch.sh's own settle time after Kodi releases the display

cd "$RUNTIME" || exit 2
: >"$CLOCKS"

export GBM_BACKENDS_PATH="$RUNTIME/lib/gbm"
export LIBGL_DRIVERS_PATH="$RUNTIME/lib/gbm"
export LD_LIBRARY_PATH="$RUNTIME/lib"
export VK_ICD_FILENAMES="$RUNTIME/etc/vulkan/icd.d/broadcom_icd.json"

(
    while :; do
        echo "$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null)"
        sleep 2
    done
) >>"$CLOCKS" &
SAMPLER=$!

# Linux reports process CPU time in USER_HZ ticks; 100 is universal but ask
# python in case this build differs.
HZ=$(python3 -c 'import os; print(os.sysconf("SC_CLK_TCK"))' 2>/dev/null || echo 100)

# run_once <frames> -> prints elapsed milliseconds, exit code, cores used
run_once() {
    frames=$1
    : >"$LOG"
    : >"$CPUT"
    local t0 t1 rc pid
    t0=$(date +%s%N)
    env -u HOME "$RUNTIME/bin/retroarch" --verbose --max-frames="$frames" \
        $APPEND $SHOT_OPTS \
        --config "$RUNTIME/config/retroarch.cfg" \
        --libretro "$RUNTIME/cores/${CORE}_libretro.so" \
        "$ROM" >>"$LOG" 2>&1 </dev/null &
    pid=$!
    # utime+stime over all threads, sampled once a second
    (
        while kill -0 "$pid" 2>/dev/null; do
            s=$(date +%s)
            t=$(awk '{print $14+$15}' "/proc/$pid/stat" 2>/dev/null) || break
            [ -n "$t" ] || break
            echo "$s $t"
            sleep 1
        done
    ) >>"$CPUT" &
    CPUP=$!
    ( sleep "$RUN_CAP_S"; kill -TERM "$pid" 2>/dev/null ) &
    local wd=$!
    wait "$pid"; rc=$?
    t1=$(date +%s%N)
    kill "$CPUP" 2>/dev/null
    kill "$wd" 2>/dev/null
    kill -0 "$wd" 2>/dev/null && kill -KILL "$wd" 2>/dev/null
    local cores
    cores=$(awk -v hz="$HZ" 'NR==1{fs=$1;ft=$2} {ls=$1;lt=$2}
             END{ if(ls>fs && lt>=ft) printf "%.2f", (lt-ft)/hz/(ls-fs); else print 0 }' "$CPUT")
    echo $(( (t1 - t0) / 1000000 )) $rc $cores
}

read -r MS_A RC_A CORES_A < <(run_once "$FRAMES_A")
read -r MS_B RC_B CORES_B < <(run_once "$FRAMES_B")

kill "$SAMPLER" 2>/dev/null; wait "$SAMPLER" 2>/dev/null
systemctl start kodi

CORE_LINE=$(grep -o 'Starting R4300 emulator: .*' "$LOG" | tail -1 | sed 's/.*: //')
STATS=$(grep -o 'Threaded video stats: Frames pushed: [0-9]*, Frames dropped: [0-9]*' "$LOG" | tail -1)
MIN_MHZ=$(awk '{if(!m||$1<m)m=$1}END{if(m)printf "%d", m/1000}' "$CLOCKS")
AVG_MHZ=$(awk '{s+=$1;n++}END{if(n)printf "%d", s/n/1000; else print 0}' "$CLOCKS")

FPS=0
DELTA_MS=$(( MS_B - MS_A ))
if [ "$RC_A" -eq 0 ] && [ "$RC_B" -eq 0 ] && [ "$DELTA_MS" -gt 0 ]; then
    FPS=$(awk -v a="$FRAMES_A" -v b="$FRAMES_B" -v d="$DELTA_MS" \
          'BEGIN{printf "%.1f", (b-a)/(d/1000)}')
fi

echo "STATE=$STATE_USED"
echo "EFFECTIVE_CPUCORE=${CORE_LINE:-unknown}"
echo "RUN_A_MS=$MS_A (exit $RC_A, ${FRAMES_A} frames)"
echo "RUN_B_MS=$MS_B (exit $RC_B, ${FRAMES_B} frames)"
echo "VIDEO_STATS=${STATS:-none}"
echo "CPU_MIN_MHZ=$MIN_MHZ"
echo "CPU_AVG_MHZ=$AVG_MHZ"
echo "CORES_USED_A=$CORES_A"
echo "CORES_USED_B=$CORES_B"
echo "FPS=$FPS"

rc=0
if [ "$RC_B" -ne 0 ]; then
    echo "VERDICT=RED run exited $RC_B (crash?)"
    rc=1
elif [ "$FPS" = "0" ]; then
    echo "VERDICT=RED could not derive FPS"
    rc=1
else
    awk -v f="$FPS" -v t="$FPS_TARGET" 'BEGIN{exit !(f < t)}' && { echo "VERDICT=RED fps $FPS < $FPS_TARGET"; rc=1; }
    [ "$rc" -eq 0 ] && echo "VERDICT=GREEN fps $FPS >= $FPS_TARGET"
fi
exit $rc