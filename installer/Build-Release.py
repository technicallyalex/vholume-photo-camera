"""Package the release using the already-tested, bundled UE4SS archive."""

import argparse
import hashlib
import re
import os
import subprocess
import tempfile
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


def build_installer(output, script, manual, loader_name, loader):
    compiler = Path(os.environ['WINDIR']) / 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
    source = Path(__file__).with_name('Setup.cs')
    exe = output.resolve() / 'VHOLUME-Installer.exe'
    with tempfile.TemporaryDirectory(dir=output) as staging:
        folder = Path(staging)
        (folder / 'Install-Photo-Camera.ps1').write_bytes(script.encode('utf-8-sig'))
        (folder / loader_name).write_bytes(loader)
        resources = [manual, *folder.iterdir()]
        subprocess.run([str(compiler), '/nologo', '/target:winexe', '/platform:x64', '/optimize+',
                        '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll',
                        '/out:' + str(exe), str(source),
                        *['/resource:' + str(f) + ',' + f.name for f in resources]], check=True)
    (output / 'SHA256SUMS.txt').write_text(digest(exe.read_bytes()) + '  ' + exe.name + '\n', encoding='ascii')
    print(exe)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--loader-bundle', type=Path, required=True,
                        help='Verified upstream UE4SS v4.0.0-83-gbe802251 ZIP')
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--version', default='1.1.5', help='Expected camera version banner')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    mod = root / 'ue4ss/Mods/VHOLUMEPhotoCamera'
    files = sorted(p for p in mod.rglob('*') if p.is_file())
    assert len(files) == 214, 'Unexpected release payload'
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
    build_installer(args.output, script, manual, loader_name, loader)


if __name__ == '__main__':
    main()
