#!/usr/bin/env python3
"""Draw the Microsoft Store package icons from the app logo.

Run by hand when the logo changes, then commit windows/msix/Assets:
    python3 windows/msix/make_assets.py
"""
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
LOGO = Image.open(HERE.parents[1] / 'assets/pngs/new_app_logo.png').convert('RGB')
OUT = HERE / 'Assets'


def crop(share):
    """The middle of the logo: small icons need less black around the mark."""
    edge = round(LOGO.width * (1 - share) / 2)
    return LOGO.crop((edge, edge, LOGO.width - edge, LOGO.height - edge))


def save(name, width, height=None, share=1.0):
    height = height or width
    side = min(width, height)
    image = Image.new('RGB', (width, height), LOGO.getpixel((2, 2)))
    mark = crop(share).resize((side, side), Image.LANCZOS)
    image.paste(mark, ((width - side) // 2, (height - side) // 2))
    image.save(OUT / f'{name}.png', optimize=True)


for old in OUT.glob('*.png'):
    old.unlink()
for scale in (100, 200, 400):
    def px(value):
        return round(value * scale / 100)
    save(f'StoreLogo.scale-{scale}', px(50), share=.72)
    save(f'Square44x44Logo.scale-{scale}', px(44), share=.72)
    save(f'Square71x71Logo.scale-{scale}', px(71))
    save(f'Square150x150Logo.scale-{scale}', px(150))
    save(f'Wide310x150Logo.scale-{scale}', px(310), px(150))
    if scale < 400:
        save(f'Square310x310Logo.scale-{scale}', px(310))
for size in (16, 24, 32, 48, 256):
    for form in ('', '_altform-unplated', '_altform-lightunplated'):
        save(f'Square44x44Logo.targetsize-{size}{form}', size, share=.72)
print(len(list(OUT.glob('*.png'))), 'icons written')
