"""Package the release using the already-tested, bundled UE4SS archive."""

import argparse
import hashlib
import re
import zipfile
from pathlib import Path


def digest(data):
    return hashlib.sha256(data).hexdigest().upper()


def archive(path, entries):
    with zipfile.ZipFile(path, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for name, data in sorted(entries.items()):
            info = zipfile.ZipInfo(name, (2026, 11, 11, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            output.writestr(info, data, compresslevel=9)
    with zipfile.ZipFile(path) as result:
        assert result.testzip() is None, path
        assert set(result.namelist()) == set(entries), path
        for name, data in entries.items():
            assert result.read(name) == data, name


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--loader-bundle', type=Path, required=True,
                        help='Verified upstream UE4SS v4.0.0-83-gbe802251 ZIP')
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--version', default='1.1.4', help='Expected camera version banner')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    mod = root / 'ue4ss/Mods/VHOLUMEPhotoCamera'
    files = sorted(p for p in mod.rglob('*') if p.is_file())
    assert len(files) == 212, 'Unexpected release payload'
    assert (mod / 'Scripts/PhotoFolder.dll').is_file()
    assert len(list((mod / 'Assets/Sounds').glob('*.mp4'))) == 33
    assert len(list((mod / 'Assets/Sounds/Variations').glob('*.mp4'))) == 36
    assert (mod / 'Assets/Sounds/Credits.txt').is_file()
    assert len(list((mod / 'Assets/Sounds/Timed').glob('*.mp4'))) == 22
    assert (mod / 'Assets/Sounds/shutter-credits.txt').is_file()
    windows_helpers = {'Tools/PhotoCameraDng.exe', 'Scripts/PhotoFolder.dll'}
    assert not any(p.is_symlink() or (p.suffix.lower() not in ('.lua', '.png', '.tga', '.mp4', '.ps1', '.txt')
                                      and p.relative_to(mod).as_posix() not in windows_helpers) for p in files)
    assert re.fullmatch(r'\d+\.\d+\.\d+(?:-[A-Za-z0-9.]+)?', args.version)
    assert ('local cameraVersion = "' + args.version + '"') in (mod / 'Scripts/main.lua').read_text(encoding='utf-8')
    args.output.mkdir(parents=True, exist_ok=True)
    entries = {p.relative_to(root).as_posix(): p.read_bytes() for p in files}
    entries['README.md'] = (root / 'GUIDE.md').read_bytes()
    for name in ('GUIDE.md','LINUX.md','RELEASE-NOTES.md'):
        entries[name]=(root/name).read_bytes()
    for name in ('PhotoFolder.cpp', 'Build.ps1'):
        entries['source/PhotoFolder/' + name] = (root / 'tools/folders' / name).read_bytes()
    for name in ('LinearDng.cs', 'Build.ps1', 'Build-Linux.sh', 'NativeDng.csproj', 'NATIVE-BUILD.json', 'LICENSE.txt', 'README.md'):
        entries['source/DNG/' + name] = (root / 'tools/dng' / name).read_bytes()
    from loader_bundle import build_loader
    loader, files_for_manual = build_loader(args.loader_bundle)
    entries.update({'Loader/' + k: v for k, v in files_for_manual.items()})
    manual = args.output / 'VHOLUME-Photo-Camera.zip'
    archive(manual, entries)

    script_path = root / 'installer/Install-Photo-Camera.ps1'
    script = script_path.read_text(encoding='utf-8-sig')
    script, count = re.subn(r'Installing Photo Camera [0-9A-Za-z.-]+ in',
                            'Installing Photo Camera ' + args.version + ' in', script)
    assert count == 1
    script, count = re.subn(r"(?m)^\$modHash = '[A-Fa-f0-9]{64}'",
                            lambda _: "$modHash = '" + digest(manual.read_bytes()) + "'", script)
    assert count == 1
    loader_name = 'UE4SS_v4.0.0-83-gbe802251-PhotoCamera.zip'
    assert digest(loader) in script, 'Bundled UE4SS hash mismatch'
    script_path.write_bytes(script.encode('utf-8-sig'))
    installer_entries = {
        'Install Photo Camera.cmd': (root / 'installer/Install Photo Camera.cmd').read_text(encoding='ascii').replace('\n', '\r\n').encode('ascii'),
        'Install-Photo-Camera.ps1': script.encode('utf-8-sig'),
        loader_name: loader,
        manual.name: manual.read_bytes(),
        'README.md': entries['README.md'],
        **{name:entries[name] for name in ('GUIDE.md','LINUX.md','RELEASE-NOTES.md')},
    }
    installer = args.output / 'VHOLUME-Photo-Camera-Installer.zip'
    archive(installer, installer_entries)
    sums = ''.join(f'{digest(p.read_bytes())}  {p.name}\n' for p in (manual, installer))
    (args.output / 'SHA256SUMS.txt').write_text(sums, encoding='utf-8')
    (args.output / 'RELEASE-NOTES.md').write_bytes((root / 'RELEASE-NOTES.md').read_bytes())
    print(f'Verified {len(files)} mod files, both archives, and the bundled UE4SS hash.')
    print(sums, end='')


if __name__ == '__main__':
    main()
