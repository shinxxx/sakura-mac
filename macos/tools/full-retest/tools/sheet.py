import os, sys
from PIL import Image, ImageDraw, ImageFont
src, out, prefix = sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else ''
files = sorted(f for f in os.listdir(src) if f.endswith('.png') and f.startswith(prefix))
done = set(open(out + '/done.txt').read().split('\n')) if os.path.exists(out + '/done.txt') else set()
files = [f for f in files if f not in done]
font = ImageFont.truetype('/System/Library/Fonts/ヒラギノ角ゴシック W3.ttc', 18)
W, H, C = 640, 420, 3
for k in range(0, len(files), 9):
    grp = files[k:k+9]
    sheet = Image.new('RGB', (W*C, (H+26)*3), 'white')
    d = ImageDraw.Draw(sheet)
    for i, f in enumerate(grp):
        im = Image.open(os.path.join(src, f)).convert('RGB'); im.thumbnail((W, H))
        x, y = (i % C)*W, (i//C)*(H+26)
        sheet.paste(im, (x, y+26)); d.text((x+4, y+2), f[:60], fill='red', font=font)
    n = f'{out}/{prefix or "all"}-{k//9:03d}.jpg'
    sheet.save(n, quality=80); print(n, len(grp))
