# -*- coding: utf-8 -*-
# script.retroarch.libreelec - launcher
#
# Usage from a Kodi favourite or shortcut:
#   RunScript(script.retroarch.libreelec, <core>, <rom_path>)
# Example:
#   RunScript(script.retroarch.libreelec, mupen64plus_next, /storage/roms/n64/Super Mario 64 (USA).z64)
#
# If invoked with no args, opens a settings/help dialog.
import os
import sys
import subprocess

import xbmc
import xbmcaddon
import xbmcgui

ADDON = xbmcaddon.Addon()
ADDON_ID = ADDON.getAddonInfo('id')
RUNTIME_DIR = '/storage/retroarch'
LAUNCH_SH = os.path.join(RUNTIME_DIR, 'launch.sh')

# Dolphin Sys consent marker. The Sys directory holds Nintendo system files
# that this addon does not bundle; they are downloaded from the public Lakka
# archive on first launch, but only after the user agrees.
SYS_CONSENT_MARKER = os.path.join(RUNTIME_DIR, 'system', 'dolphin-emu', '.sys-consent')
SYS_DIR = os.path.join(RUNTIME_DIR, 'system', 'dolphin-emu', 'Sys')


def log(msg, level=xbmc.LOGINFO):
    xbmc.log('%s: %s' % (ADDON_ID, msg), level)


def show_help():
    addon_name = ADDON.getAddonInfo('name')
    msg = (
        "Wire this to a Kodi favourite using:\n"
        "RunScript(%s, <core>, <rom_path>)\n\n"
        "Example: RunScript(%s, mupen64plus_next, "
        "/storage/roms/n64/Super Mario 64 (USA).z64)\n\n"
        "Bundled cores: mupen64plus_next, dolphin"
    ) % (ADDON_ID, ADDON_ID)
    xbmcgui.Dialog().textviewer(addon_name, msg)


def ensure_sys_consent():
    """Prompt once for consent to download Dolphin's Nintendo system files.

    Returns True if the user agreed (and the marker is recorded), else False.
    """
    if os.path.isfile(SYS_CONSENT_MARKER):
        return True

    addon_name = ADDON.getAddonInfo('name')
    heading = '%s: GameCube/Wii system files' % addon_name
    text = (
        'Dolphin requires Nintendo system files (the "Sys" directory) to run '
        'GameCube and Wii games.\n\n'
        'This addon does not bundle them. With your agreement they will be '
        'downloaded once, from the public Lakka archive, to:\n'
        '  /storage/retroarch/system/dolphin-emu/Sys\n\n'
        'These files are owned by Nintendo and are not covered by an open-source '
        'licence. Only proceed if you are legally able to obtain them in your '
        'region.\n\n'
        'Download now?' 
    )
    dialog = xbmcgui.Dialog()
    if not dialog.yesno(heading, text, yes='Download', no='Cancel'):
        log('user declined Dolphin Sys download', xbmc.LOGWARNING)
        dialog.notification(
            ADDON_ID, 'GameCube/Wii launch cancelled.',
            xbmcgui.NOTIFICATION_INFO, 5000)
        return False

    # Record consent; the actual download happens in launch.sh via
    # fetch-dolphin-sys.sh.
    try:
        os.makedirs(os.path.dirname(SYS_CONSENT_MARKER), exist_ok=True)
        with open(SYS_CONSENT_MARKER, 'w') as f:
            f.write('consent\n')
        log('Dolphin Sys consent recorded at %s' % SYS_CONSENT_MARKER)
    except OSError as exc:
        log('failed to record Sys consent: %s' % exc, xbmc.LOGERROR)
        return False
    return True


def main(argv):
    if len(argv) < 3:
        show_help()
        return 0

    core = argv[1]
    rom = argv[2]

    if not os.path.isfile(LAUNCH_SH):
        xbmcgui.Dialog().notification(
            ADDON_ID,
            'Runtime not installed yet (%s missing). Wait for first-run setup or restart Kodi.' % LAUNCH_SH,
            xbmcgui.NOTIFICATION_ERROR, 8000)
        log('runtime missing: %s' % LAUNCH_SH, xbmc.LOGERROR)
        return 1

    if not os.path.isfile(rom):
        xbmcgui.Dialog().notification(
            ADDON_ID, 'ROM not found: %s' % rom,
            xbmcgui.NOTIFICATION_ERROR, 6000)
        log('rom not found: %s' % rom, xbmc.LOGERROR)
        return 1

    # Dolphin needs its Sys directory. If it is not installed yet, ask the user
    # for consent to download the Nintendo system files from the Lakka archive.
    if core == 'dolphin' and not (
            os.path.isdir(SYS_DIR) and os.path.isfile(os.path.join(SYS_DIR, 'codehandler.bin'))):
        if not ensure_sys_consent():
            return 1

    cmd = [
        'systemd-run', '--no-block', '--collect',
        '--unit=retroarch-launcher',
        '--working-directory=' + RUNTIME_DIR,
        LAUNCH_SH, core, rom,
    ]
    log('systemd-run: %s' % ' '.join(cmd))
    subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        close_fds=True, start_new_session=True,
    )
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
