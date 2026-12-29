"""Build the four-file engine19 loader from the pinned upstream archive."""
import hashlib
import io
from pathlib import Path
import runpy
import zipfile


def build_loader(archive):
    pins = runpy.run_path(str(Path(__file__).resolve().parents[1] / 'tools/stage-loader-preview.py'))
    raw = archive.read_bytes()
    if hashlib.sha256(raw).hexdigest() != pins['SHA']:
        raise ValueError('Expected upstream ' + pins['ARCHIVE'])
    with zipfile.ZipFile(io.BytesIO(raw)) as source:
        files = {k: source.read(k) for k in ('dwmapi.dll', 'ue4ss/UE4SS.dll',
                                           'ue4ss/LICENSE', 'ue4ss/UE4SS-settings.ini')}
    for k, expected in pins['BINARY'].items():
        if hashlib.sha256(files[k]).hexdigest() != expected:
            raise ValueError('Wrong engine19 binary ' + k)
    ini = 'ue4ss/UE4SS-settings.ini'
    if files[ini].count(b'EnableDumping = 1') != 1:
        raise ValueError('Unexpected engine19 crash setting')
    files[ini] = files[ini].replace(b'EnableDumping = 1', b'EnableDumping = 0')
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, 'w') as output:
        for name, data in files.items():
            entry = zipfile.ZipInfo(name, (2026, 12, 28, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            output.writestr(entry, data)
    return buffer.getvalue(), files
