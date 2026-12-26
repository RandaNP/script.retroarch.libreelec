#!/bin/sh
# fetch-dolphin-sys.sh - download Dolphin's Sys directory from the Lakka tar
# into /storage/retroarch/system/dolphin-emu/Sys.
#
# Why a fetch and not a bundled copy: the Sys directory contains Nintendo
# system files (IOS firmware, GameCube/Wii ROM blobs). They are NOT under an
# open-source licence, so this addon does not redistribute them. Instead the
# user's device downloads them once, on first Dolphin launch, from the public
# Lakka release tarball. Consent is collected by the addon (default.py) before
# this script is allowed to run.
#
# Usage: fetch-dolphin-sys.sh
# Exit 0 on success or when Sys is already present; non-zero on failure.

set -eu

RUNTIME=/storage/retroarch
SYS_DST="$RUNTIME/system/dolphin-emu/Sys"
STAMP="$RUNTIME/system/dolphin-emu/.sys-fetched"
LOG="$RUNTIME/fetch-sys.log"

# Lakka release tarball (same source the addon build uses). Pi4 image; cores
# and Sys are aarch64 and work on Pi5 too.
TAR_URL="https://github.com/libretro/Lakka-LibreELEC/releases/download/v6.1/Lakka-RPi4.aarch64-6.1.tar"
INNER_DIR="Lakka-RPi4.aarch64-6.1"
SYS_PATH_IN_SQUASHFS="usr/share/retroarch/system/dolphin-emu/Sys"

log() {
    echo "$(date) $*" >>"$LOG"
}

# Already fetched? Nothing to do.
if [ -d "$SYS_DST" ] && [ -f "$SYS_DST/codehandler.bin" ] && [ -f "$STAMP" ]; then
    log "Sys already present at $SYS_DST; nothing to do"
    exit 0
fi

log "fetching Dolphin Sys from $TAR_URL"

WORK=$(mktemp -d -t fetchsys.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

TAR="$WORK/lakka.tar"
# Download the ~950MB tarball. (No sha256 sidecar check here: this is a
# convenience fetch of data files, not a security-critical binary.)
if ! curl -fL --progress-bar "$TAR_URL" -o "$TAR"; then
    log "ERROR: download failed: $TAR_URL"
    echo "Failed to download Dolphin system files. Check network and try again." >&2
    exit 1
fi

log "extracting $SYS_PATH_IN_SQUASHFS from tar"
tar -xf "$TAR" -C "$WORK" "$INNER_DIR/target/SYSTEM"
SQFS="$WORK/$INNER_DIR/target/SYSTEM"

log "unsquashing Sys"
ROOT="$WORK/root"
unsquashfs -no-xattrs -d "$ROOT" "$SQFS" "$SYS_PATH_IN_SQUASHFS" >/dev/null

SRC="$ROOT/$SYS_PATH_IN_SQUASHFS"
if [ ! -d "$SRC" ] || [ ! -f "$SRC/codehandler.bin" ]; then
    log "ERROR: Sys not found in tarball at $SRC"
    echo "Dolphin system files were not found in the Lakka archive." >&2
    exit 1
fi

mkdir -p "$(dirname "$SYS_DST")"
rm -rf "$SYS_DST"
cp -a "$SRC" "$SYS_DST"
touch "$STAMP"

log "Sys installed at $SYS_DST ($(du -sh "$SYS_DST" | awk '{print $1}'))"
exit 0