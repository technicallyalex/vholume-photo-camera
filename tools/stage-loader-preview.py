"""Create a local, camera-only QA fixture. No game detection or installation."""
import argparse
from hashlib import sha256
from pathlib import Path
import shutil
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
MOD = Path('ue4ss/Mods/VHOLUMEPhotoCamera')
# Experimental build 83 contains the changelog for 82. The DLL reports 35126df9.
ARCHIVE = 'UE4SS_v4.0.0-83-gbe802251.zip'
SHA = '3bf0f9d3aa128d59888456af60880f57af80cdced4db81698bcb31d5053c36b4'
BINARY = {
    'ue4ss/UE4SS.dll': '153fef0c67b27cae93b82c89a5b70429f7bcdab6f30d49e5e0e6d1b763140543',
    'dwmapi.dll': 'f4477a8f19bb6e9ab1f571a1c430344ac7b81d2f9ad9a975b3135cbcd3dba083',
}


def stage(archive, name):
    if not name.isalnum() or len(name) > 40:
        raise ValueError('Use an alphanumeric fixture name.')
    work = ROOT / '.work'
    if work.resolve() != work:
        raise ValueError('Use a local work directory.')
    if sha256(archive.read_bytes()).hexdigest() != SHA:
        raise ValueError('Expected the verified upstream ' + ARCHIVE)
    out = work / ('loader-preview-' + name)
    with ZipFile(archive) as z:
        data = {k: z.read(k) for k in (*BINARY, 'ue4ss/LICENSE', 'ue4ss/UE4SS-settings.ini')}
    for path, expected in BINARY.items():
        if sha256(data[path]).hexdigest() != expected:
            raise ValueError('Unexpected ' + path)
    # Suppress the loader's foreground fatal-error dialog on the QA desktop.
    # Do not use a live game's settings or modify the source archive.
    ini = 'ue4ss/UE4SS-settings.ini'
    if data[ini].count(b'EnableDumping = 1') != 1:
        raise ValueError('Unknown crash dialog setting')
    data[ini] = data[ini].replace(b'EnableDumping = 1', b'EnableDumping = 0')
    out.mkdir(parents=True, exist_ok=False)
    for path, content in data.items():
        dest = out / path
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(content)
    shutil.copytree(ROOT / MOD, out / MOD)
    (out / 'ue4ss/Mods/mods.txt').write_text('')
    (out / 'ue4ss/Mods/mods.json').write_text('[]\n')
    return out


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path, help=ARCHIVE)
    parser.add_argument('name', help='New QA fixture name under .work')
    args = parser.parse_args()
    print(stage(args.archive, args.name))
