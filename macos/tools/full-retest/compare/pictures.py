#!/usr/bin/env python3
"""2 つのフォルダの同じ名前の絵を比べる：pictures.py <前のフォルダ> <後のフォルダ> <出す所> [名前（.png なし） …]
違う所だけを左右（横に長ければ上下）に並べて出す。左・上が前"""
import os
import sys
from PIL import Image, ImageChops


def load(path):
    """透明な地は白で塗る（そのまま RGB にすると黒い地になって、黒い字の違いを見落とす）"""
    image = Image.open(path).convert('RGBA')
    white = Image.new('RGBA', image.size, 'white')
    white.alpha_composite(image)
    return white.convert('RGB')


before, after, out = sys.argv[1:4]
os.makedirs(out, exist_ok=True)
x, y = ({n for n in os.listdir(d) if n.endswith('.png')} for d in (before, after))
names = [n + '.png' for n in sys.argv[4:]] or sorted(x & y)
if len(sys.argv) == 4:
    print('絵', len(x), len(y), '片方だけ', sorted(x ^ y)[:10])
found = 0
for name in names:
    p, q = (load(os.path.join(d, name)) for d in (before, after))
    w, h = max(p.width, q.width), max(p.height, q.height)
    A, B = Image.new('RGB', (w, h), 'magenta'), Image.new('RGB', (w, h), 'magenta')
    A.paste(p)
    B.paste(q)
    change = ImageChops.difference(A, B)
    box = change.getbbox()
    if not box:
        continue
    found += 1
    print(f'{name}\t違う点 {sum(change.convert("L").histogram()[1:])}\t範囲 {box}\t一番大きい差 {max(e[1] for e in change.getextrema())}' + ('' if p.size == q.size else f'\t大きさ {p.size} → {q.size}'))
    x0, y0, x1, y1 = max(0, box[0] - 40), max(0, box[1] - 30), min(w, box[2] + 40), min(h, box[3] + 30)
    P, Q = A.crop((x0, y0, x1, y1)), B.crop((x0, y0, x1, y1))
    tall = P.width > P.height * 1.3
    both = Image.new('RGB', (P.width, P.height * 2 + 6) if tall else (P.width * 2 + 6, P.height), (255, 0, 0))
    both.paste(P, (0, 0))
    both.paste(Q, (0, P.height + 6) if tall else (P.width + 6, 0))
    both.save(os.path.join(out, name))
print('違う絵', found, '→', out)
