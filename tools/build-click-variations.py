"""Generate short AAC pitch variants from the assigned camera sounds."""
from pathlib import Path
import subprocess

sounds = Path(__file__).resolve().parents[1] / 'ue4ss/Mods/VHOLUMEPhotoCamera/Assets/Sounds'
cues = ('select', 'navigate', 'tab', 'focus', 'fine', 'aperture', 'speed', 'iso', 'lens')
rates = (47280, 47640, 48360, 48720)


def build():
    output = sounds / 'Variations'
    output.mkdir(exist_ok=True)
    for cue in cues:
        source = sounds / (cue + '.mp4')
        for number, rate in enumerate(rates, 1):
            target = output / f'{cue}-{number}.mp4'
            subprocess.run([
                'ffmpeg', '-nostdin', '-loglevel', 'error', '-y', '-i', str(source),
                '-map', '0:a:0', '-map_metadata', '-1',
                '-af', f'aresample=48000,asetrate={rate},aresample=48000',
                '-c:a', 'aac', '-b:a', '160k', '-ac', '2', '-movflags', '+faststart', str(target)
            ], check=True)


if __name__ == '__main__':
    build()
