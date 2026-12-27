#!/bin/sh
# /storage/retroarch/launch.sh - Sideloaded RetroArch launcher for LibreELEC
# Working recipe verified 2026-05-10: NO --log-file, NO ld-linux wrapper,
# paren-free rom path, plain sleep after kodi stop.
CORE_NAME="${1:?core name required}"
ROM_IN="${2:?rom path required}"
CORE="/storage/retroarch/cores/${CORE_NAME}_libretro.so"
[ -f "$CORE" ]   || { echo "core not found: $CORE" >&2; exit 1; }
[ -f "$ROM_IN" ] || { echo "rom not found: $ROM_IN" >&2; exit 1; }

# Dolphin needs its Sys directory (Nintendo system files). The addon does not
# bundle them (licence); they are fetched once on first launch, after the user
# has given consent in the addon UI. If consent was not recorded, abort here
# rather than downloading without agreement.
if [ "$CORE_NAME" = "dolphin" ]; then
    SYS_DST="/storage/retroarch/system/dolphin-emu/Sys"
    CONSENT="/storage/retroarch/system/dolphin-emu/.sys-consent"
    if [ ! -d "$SYS_DST" ] || [ ! -f "$SYS_DST/codehandler.bin" ]; then
        if [ ! -f "$CONSENT" ]; then
            echo "Dolphin system files not installed and consent not recorded." >&2
            exit 2
        fi
        /storage/retroarch/fetch-dolphin-sys.sh || {
            echo "Failed to fetch Dolphin system files." >&2
            exit 1
        }
    fi
fi

# Copy rom to paren-free path (avoids shell-expansion/quoting issues that
# previously caused segfaults during init).
ROM_BASENAME=$(basename "$ROM_IN" | tr -d "()" | tr " " _)
ROM=/tmp/$ROM_BASENAME
cp -f "$ROM_IN" "$ROM"

LOG=/storage/retroarch/launch.log
{
    echo "==== $(date) ===="
    echo "core: $CORE"
    echo "rom:  $ROM_IN -> $ROM"
} >> "$LOG"

systemctl stop kodi 2>/dev/null
sleep 3

cd /storage/retroarch
# RetroArch expands "~/..." config paths via HOME. The shipped config uses
# ~ paths (upstream design); without HOME they resolve literally and the core
# misses system files. Export HOME so ~ always means /storage.
export HOME=/storage
export GBM_BACKENDS_PATH=/storage/retroarch/lib/gbm
export LIBGL_DRIVERS_PATH=/storage/retroarch/lib/gbm
export LD_LIBRARY_PATH=/storage/retroarch/lib
export VK_ICD_FILENAMES=/storage/retroarch/etc/vulkan/icd.d/broadcom_icd.json

/storage/retroarch/bin/retroarch \
    --verbose \
    --config /storage/retroarch/config/retroarch.cfg \
    --libretro "$CORE" \
    "$ROM" >> "$LOG" 2>&1
RC=$?

echo "ra exit: $RC" >> "$LOG"

systemctl reset-failed kodi 2>/dev/null
systemctl start kodi
exit $RC
