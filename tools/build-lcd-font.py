"""Build the redistributable LCD glyph atlas from the official OFL font source.
Source TTF and OFL.txt must already be in .work/lcd-font-source.
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
import hashlib, shutil

root = Path(__file__).resolve().parents[1]
source = root / '.work/lcd-font-source'
out = root / 'ue4ss/Mods/VHOLUMEPhotoCamera/Assets/Fonts'
out.mkdir(parents=True, exist_ok=True)
font = ImageFont.truetype(str(source/'RobotoCondensed.ttf'), 256)
font.set_variation_by_axes([500])
chars = set(chr(i) for i in range(32, 127))
chars.update('‹›←→↑↓°±…—–×÷•‘’“”éèàöü')
atlas = Image.new('RGBA', (2048, 4096), (255,255,255,0))
draw = ImageDraw.Draw(atlas)
x = y = 4
row = 0
glyphs = []
for c in sorted(chars):
    left, top, right, bottom = font.getbbox(c, anchor='lt')
    # 'ls' anchors to baseline; record the vertical bearing for line placement.
    bearing = font.getbbox(c, anchor='ls')[1]
    w, h = max(1,right-left), max(1,bottom-top)
    if x+w+4 > atlas.width: x=4; y+=row+8; row=0
    assert y+h+4 <= atlas.height
    draw.text((x-left, y), c, font=font, fill=(255,255,255,255), anchor='lt')
    glyphs.append(f'[{ord(c)}]={{{x},{y},{w},{h},{left},{bearing},{font.getlength(c):.4f}}}')
    x += w+8
    row = max(row,h)
atlas.save(out/'LCDGlyphs.png', optimize=True)
(out/'glyphs.lua').write_text('-- VH LCD Glyphs; derived from Roboto Condensed, SIL OFL 1.1. See OFL.txt.\n'
    +'return {em=256,width=2048,height=4096,ascent=238,glyphs={\n'+',\n'.join(glyphs)+'\n}}\n')
shutil.copy2(source/'OFL.txt',out/'OFL.txt')
(out/'SOURCES.txt').write_text('VH LCD Glyphs - rasterized at 256 px, weight 500 from Roboto Condensed.\n'
    +'Copyright 2011 The Roboto Project Authors. SIL Open Font License 1.1; see OFL.txt.\n'
    +'Source: https://github.com/google/fonts/tree/main/ofl/robotocondensed\n'
    +'Font SHA256: '+hashlib.sha256((source/'RobotoCondensed.ttf').read_bytes()).hexdigest()+'\n'
    +'Atlas generator: tools/build-lcd-font.py in the source project.\n')
print(f'Built {len(glyphs)} glyphs, {atlas.width}x{atlas.height}, {(out/"LCDGlyphs.png").stat().st_size} bytes')
