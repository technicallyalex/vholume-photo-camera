#!/usr/bin/env python3
"""Install VHOLUME Photo Camera's Linux/Proton preview without root access."""

import argparse
import hashlib
import json
import os
import re
import shlex
import shutil
import stat
import sys
import tempfile
import uuid
import zipfile
from datetime import datetime
from pathlib import Path, PurePosixPath

APP_ID = '4131730'
MOD_NAME = 'VHOLUMEPhotoCamera'
VERSION = '1.1.3'
EXPECTED_MOD_FILES = 136
MOD_ARCHIVE = 'VHOLUME-Photo-Camera-Linux-Mod.zip'
LOADER_ARCHIVE = 'UE4SS_v4.0.0-83-gbe802251-PhotoCamera.zip'
MOD_SHA256 = '74ed6444efe37d5ac6cdb2ccdf2bf95d9514cb63d0b818274146e9137563ae30'
LOADER_SHA256 = '4a4d69f6f9e3c1c2329aa631c7da0df01a26eea7039aba54e1acb7a3ab0c927e'
LOADER_DLL_SHA256 = '153fef0c67b27cae93b82c89a5b70429f7bcdab6f30d49e5e0e6d1b763140543'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def game_bin(path):
    path = Path(path).expanduser().resolve()
    for candidate in (path, path / 'VHOLUME/Binaries/Win64'):
        if (candidate / 'VHOLUME-Win64-Shipping.exe').is_file():
            return candidate
    raise ValueError('Cannot find VHOLUME-Win64-Shipping.exe in the selected game folder')


def steam_games(home=None):
    home = home or Path.home()
    roots = [home / '.local/share/Steam', home / '.steam/steam', home / '.steam/root',
             home / '.var/app/com.valvesoftware.Steam/.local/share/Steam']
    if os.environ.get('XDG_DATA_HOME'):
        roots.insert(0, Path(os.environ['XDG_DATA_HOME']) / 'Steam')
    libraries = set(p.resolve() for p in roots if p.is_dir())
    for root in list(libraries):
        vdf = root / 'steamapps/libraryfolders.vdf'
        if vdf.is_file():
            for value in re.findall(r'"path"\s*"((?:\\.|[^"\\])*)"', vdf.read_text(encoding='utf-8')):
                libraries.add(Path(value.replace('\\\\', '\\').replace('\\"', '"')).expanduser().resolve())
    found = set()
    for library in libraries:
        manifest = library / ('steamapps/appmanifest_' + APP_ID + '.acf')
        if not manifest.is_file():
            continue
        match = re.search(r'"installdir"\s*"([^"/\\]+)"', manifest.read_text(encoding='utf-8'))
        if not match or match[1] in ('.', '..'):
            continue
        try:
            found.add(game_bin(library / 'steamapps/common' / match[1]))
        except ValueError:
            pass
    return sorted(found)


def default_prefix(bin_path):
    for parent in bin_path.parents:
        if parent.name == 'steamapps':
            return parent / ('compatdata/' + APP_ID + '/pfx')
    return None


def game_running(proc=Path('/proc')):
    if not proc.is_dir():
        return False
    for path in proc.glob('[0-9]*/cmdline'):
        try:
            words = path.read_bytes().split(b'\0')
        except OSError:
            continue
        if any(word.replace(b'\\', b'/').split(b'/')[-1].lower()
               in (b'vholume.exe', b'vholume-win64-shipping.exe') for word in words):
            return True
    return False


def check_directory(path):
    if path.is_symlink() or (path.exists() and not path.is_dir()):
        raise ValueError('Custom/symlinked mod paths require manual installation: ' + str(path))


def check_inputs(package, bin_path):
    for name, expected in ((MOD_ARCHIVE, MOD_SHA256), (LOADER_ARCHIVE, LOADER_SHA256)):
        file = package / name
        if not file.is_file() or digest(file) != expected:
            raise ValueError('Missing or damaged archive: ' + name)
    loader = bin_path / 'ue4ss'
    for path in (loader, loader / 'Mods', loader / 'Mods' / MOD_NAME):
        check_directory(path)
    proxy, core = bin_path / 'dwmapi.dll', loader / 'UE4SS.dll'
    existing = proxy.is_file() and core.is_file()
    if not existing and any(p.exists() for p in (proxy, core, bin_path / 'UE4SS.dll', bin_path / 'xinput1_3.dll')):
        raise ValueError('Partial or custom UE4SS loader found; resolve it before using this installer')
    config = loader / 'UE4SS-settings.ini'
    if any(x.is_symlink() for x in (proxy,core,config)):
        raise ValueError('Custom loader paths require manual upgrade. See GUIDE.md')
    if not existing:
        return 'fresh'
    if digest(core) == LOADER_DLL_SHA256 and digest(proxy) == 'f4477a8f19bb6e9ab1f571a1c430344ac7b81d2f9ad9a975b3135cbcd3dba083':
        return 'current'
    mods = loader / 'Mods'
    if (digest(core) == '2ad348bf2025bd26b2aa63b478d9813afbd4e656c9bcfb3fdf6752c4d285f298'
            and digest(proxy) == '8afd615b5c33c34bb2822af01dfe862097a8a82e1a1bd7888268e6467f4e1627'
            and config.is_file() and digest(config) == '4e9bbdb5f50a6dcaffe4046edb2d78669255c7adc079af98e8d3e364c3593e74'
            and (mods/MOD_NAME/'Scripts/main.lua').is_file()
            and not any(x.is_dir() and x.name != MOD_NAME for x in mods.iterdir())):
        return 'legacy'
    raise ValueError('Shared or customized UE4SS loader. Review manual upgrade in GUIDE.md.')


def extract_mod(archive, destination):
    prefix = 'ue4ss/Mods/' + MOD_NAME + '/'
    count = 0
    for entry in archive.infolist():
        if not entry.filename.startswith(prefix) or entry.is_dir():
            continue
        name = PurePosixPath(entry.filename[len(prefix):])
        if not name.parts or name.is_absolute() or '..' in name.parts or '\\' in str(name):
            raise ValueError('Unsafe path in mod archive')
        if stat.S_ISLNK(entry.external_attr >> 16):
            raise ValueError('Symlink in mod archive')
        path = destination.joinpath(*name.parts)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(archive.read(entry))
        count += 1
    if count != EXPECTED_MOD_FILES or not (destination / 'Scripts/main.lua').is_file():
        raise ValueError('Unexpected mod payload')


def launch_option(bin_path):
    return 'python3 ' + shlex.quote(str(bin_path / 'ue4ss/Mods' / MOD_NAME / 'Proton/bridge.py')) + ' %command%'


def install(package, bin_path, prefix=None, dry_run=False, running_check=game_running):
    bin_path = game_bin(bin_path)
    mode = check_inputs(package, bin_path)
    if running_check():
        raise RuntimeError('Close VHOLUME before installing')
    prefix = Path(prefix).expanduser().resolve() if prefix else default_prefix(bin_path)
    if dry_run:
        print('Dry run OK. Game:', bin_path)
        print('Steam launch option:', launch_option(bin_path))
        return None
    loader = bin_path / 'ue4ss'
    mods = loader / 'Mods'
    destination = mods / MOD_NAME
    stage = Path(tempfile.mkdtemp(prefix='.PhotoCamera-install-', dir=bin_path))
    backup = None
    created = []
    saved = []
    try:
        pending = stage / MOD_NAME
        with zipfile.ZipFile(package / MOD_ARCHIVE) as archive:
            extract_mod(archive, pending)
        proton = pending / 'Proton'
        (proton / 'ipc').mkdir(mode=0o700)
        (proton / 'install.json').write_text(json.dumps({'prefix': str(prefix) if prefix else None,
            'app_id': APP_ID, 'version': VERSION}, indent=2) + '\n', encoding='utf-8')
        (proton / 'launch.sh').chmod(0o755)
        (proton / 'Native/PhotoCameraDng').chmod(0o755)
        if running_check():
            raise RuntimeError('VHOLUME started during installation; close it and retry')
        mods.mkdir(parents=True, exist_ok=True)
        if mode == 'legacy':
            previous = loader / ('PhotoCamera-loader-backup-' + uuid.uuid4().hex)
            previous.mkdir()
            for path in (bin_path/'dwmapi.dll', loader/'UE4SS.dll', loader/'UE4SS-settings.ini'):
                to = previous / path.name
                path.rename(to)
                saved.append((to,path))
        if mode != 'current':
            with zipfile.ZipFile(package / LOADER_ARCHIVE) as archive:
                for name in ('dwmapi.dll', 'ue4ss/UE4SS.dll', 'ue4ss/LICENSE', 'ue4ss/UE4SS-settings.ini'):
                    target = bin_path / name
                    if target.exists() and name in ('ue4ss/LICENSE', 'ue4ss/UE4SS-settings.ini'):
                        continue
                    data = archive.read(name)
                    with target.open('xb') as stream:
                        created.append((target, hashlib.sha256(data).hexdigest()))
                        stream.write(data)
        if destination.exists():
            backup = loader / ('PhotoCamera-backup-' + datetime.now().strftime('%Y%m%d-%H%M%S') + '-' + uuid.uuid4().hex[:8])
            destination.rename(backup)
        pending.rename(destination)
    except BaseException:
        if backup and backup.exists() and not destination.exists():
            backup.rename(destination)
        for path, expected in reversed(created):
            if path.is_file() and digest(path) == expected:
                path.unlink()
        for src, dst in saved:
            src.rename(dst)
        raise
    finally:
        if stage.parent.resolve() != bin_path.resolve() or not stage.name.startswith('.PhotoCamera-install-') or stage.is_symlink():
            raise RuntimeError('Unexpected installation staging path')
        shutil.rmtree(stage)
    option = launch_option(bin_path)
    (loader / 'PhotoCamera-Linux-Launch-Options.txt').write_text(option + '\n', encoding='utf-8')
    print('Installed Photo Camera '+VERSION+' Linux/Proton.')
    if saved:
        print('Previous loader backed up to:', previous)
    if backup:
        print('Previous mod backed up to:', backup)
    print('Steam > VHOLUME > Properties > Launch Options:\n' + option)
    if not prefix or not (prefix / 'drive_c').is_dir():
        print('Run the game once through Proton to create its prefix. The launcher also reads Steam\'s prefix environment.')
    return backup


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--game-path', type=Path, help='VHOLUME folder from Steam > Browse local files')
    parser.add_argument('--prefix', type=Path, help='Custom Proton pfx directory, if needed')
    parser.add_argument('--dry-run', action='store_true', help='Validate without writing files')
    args = parser.parse_args(argv)
    if sys.platform != 'linux' or sys.version_info < (3, 9):
        raise RuntimeError('Run this installer on Linux with Python 3.9 or newer')
    bins = [game_bin(args.game_path)] if args.game_path else steam_games()
    if len(bins) != 1:
        for path in bins:
            print('Found:', path)
        raise RuntimeError('Use --game-path with the VHOLUME folder from Steam > Browse local files')
    if args.dry_run:
        return install(Path(__file__).resolve().parent, bins[0], args.prefix, True)
    import fcntl
    with (bins[0] / '.PhotoCamera-installer.lock').open('w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        install(Path(__file__).resolve().parent, bins[0], args.prefix)


if __name__ == '__main__':
    try:
        main()
    except Exception as error:
        print('Photo Camera installer:', error, file=sys.stderr)
        sys.exit(1)
