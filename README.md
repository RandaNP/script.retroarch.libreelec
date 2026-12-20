# script.retroarch.libreelec

A Kodi add-on that ships a pre-tuned **RetroArch** (Lakka v6.1 build) plus the **Mupen64Plus-Next** (N64) and **Dolphin** (GameCube/Wii) cores, configured for smooth gameplay on a **Raspberry Pi 4/5 running LibreELEC**.

This is the result of a long debugging session getting Super Mario 64 playable on a vanilla LibreELEC install — the bundled `game.libretro.*` shims weren't quite cutting it, so this addon installs RetroArch as a sideloaded runtime that takes over the screen via KMS, then hands control back to Kodi on exit.

## What's in the bundle

- `retroarch` 1.22.2 (from Lakka v6.1, AArch64)
- `mupen64plus_next_libretro.so` (N64)
- `dolphin_libretro.so` plus the Dolphin `Sys` directory (GameCube/Wii)
- A `retroarch.cfg` tuned for Pi 4/5: 1080p60, no bilinear upscale, threaded video, low-latency audio.
- A `Mupen64Plus-Next.opt` tuned for SM64/MK64: HLE RSP + GLideN64 RDP + ThreadedRenderer + FrameDuping + 640×480 internal res, HW lighting, 3-point bilinear, cached interpreter.
- A Vulkan ICD pointing at the bundled Broadcom V3DV driver (for parallel-rdp experiments).
- The full RetroArch joypad-autoconfig database (Logitech F310 verified working).
- A `launch.sh` that stops Kodi, runs RetroArch fullscreen on KMS, restores Kodi when you quit.

## Hardware

| Tested | Status |
|--------|--------|
| Raspberry Pi 4B 2 GB, LibreELEC 12.x (Kodi Omega) | ✅ SM64 playable at 1080p60 |
| Raspberry Pi 5 | ✅ SM64 / MK64 smooth at 60fps (640×480, cached interpreter) |
| Other LibreELEC | Not supported (binaries are aarch64) |

## Install

1. Download the latest `script.retroarch.libreelec-<version>.zip` from the [Releases](https://github.com/guysoft/script.retroarch.libreelec/releases) page.
2. Copy it onto your LibreELEC box (e.g. SCP into `/storage/`, or use the SMB share).
3. Kodi → **Add-ons** → **Install from zip file** → pick the zip.
4. On first run the addon copies its `runtime/` tree into `/storage/retroarch/`. This takes 5-10 seconds and only happens once per version.

## Use

The addon registers itself as `script.retroarch.libreelec`. To launch a ROM, create a Kodi favourite that runs:

```
RunScript(script.retroarch.libreelec, mupen64plus_next, /storage/roms/n64/Super Mario 64 (USA).z64)
```

Arguments are: `<core_name>` (without the `_libretro.so` suffix) and `<absolute_path_to_rom>`.

The launcher will stop Kodi, run RetroArch full-screen, and restore Kodi when you exit.

### Recommended favourites

Edit `~/.kodi/userdata/favourites.xml` (or use Kodi's Favourites menu) to add:

```xml
<favourite name="Super Mario 64" thumb="">RunScript(script.retroarch.libreelec,mupen64plus_next,/storage/roms/n64/Super Mario 64 (USA).z64)</favourite>
```

## Troubleshooting

- **No video / Kodi never comes back:** check `/storage/retroarch/launch.log`.
- **Gamepad not detected:** verify it appears in `ls /dev/input/by-id/`. The bundled autoconfig handles common pads (Logitech F310 etc).
- **Audio crackling under load:** the audio harness in `tools/` (deployable from the source repo) lets you measure ALSA buffer drain. Set `audio_latency` higher in `/storage/retroarch/config/retroarch.cfg` if you see >50% drain.
- **Want to tweak settings:** edit `/storage/retroarch/config/retroarch.cfg` directly. `config_save_on_exit = "false"` is set so RetroArch will not clobber your edits when you quit.
- **N64 exits immediately (ra exit 139):** the bundled Lakka v6.1 dynamic recompiler segfaults at init on aarch64. The shipped config pins `mupen64plus-cpucore = "cached_interpreter"`; don't switch to a dynarec until upstream fixes it.
- **Benchmarking a config:** `scripts/measure-n64.sh` reports achieved FPS and CPU saturation on the box and exits non-zero below the target, so changes can be A/B-tested without playing.

## Building from source

CI builds the addon from `recipe/runtime.yaml`. To build locally on x86_64 Linux:

```bash
sudo apt-get install -y squashfs-tools zip curl
scripts/build-addon.sh 0.1.0-dev
# → dist/script.retroarch.libreelec-0.1.0-dev.zip
```

The build script downloads the Lakka v6.1 RPi4 image (~950 MB), verifies its sha256, extracts the SquashFS rootfs, and assembles the addon.

## Releasing

Tag a version and push:

```bash
git tag v0.1.0
git push origin v0.1.0
```

GitHub Actions will build and publish the zip to the Releases page automatically.

## Credits

- [Lakka](https://www.lakka.tv/) — for the RetroArch build and core packaging.
- [libretro/Mupen64Plus-Next](https://github.com/libretro/mupen64plus-libretro-nx) — the N64 core.
- [LibreELEC](https://libreelec.tv/) — the host OS.

## License

GPL-3.0-or-later (matches the upstream RetroArch + cores). The bundled binaries
are redistributed unmodified under their own respective licenses.

> Note: the bundled Dolphin `Sys` directory (GameCube/Wii system files) may carry
> redistribution restrictions; review before publishing a release.
