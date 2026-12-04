import sys, os
from PIL import Image, ImageDraw
w, m, out = sys.argv[1:4]
os.makedirs(out, exist_ok=True)
names = sorted(set(os.listdir(w)) | set(os.listdir(m)))
for n in names:
    if not n.endswith('.png'): continue
    ims = []
    for d in (w, m):
        p = os.path.join(d, n)
        ims.append(Image.open(p).convert('RGB') if os.path.exists(p) else Image.new('RGB', (200, 100), 'gray'))
    # Mac shots are 2x; halve to compare at the same scale
    a, b = ims
    if b.width > a.width * 1.5: b = b.resize((b.width // 2, b.height // 2), Image.LANCZOS)
    H = max(a.height, b.height) + 20
    c = Image.new('RGB', (a.width + b.width + 30, H), 'white')
    c.paste(a, (0, 20)); c.paste(b, (a.width + 30, 20))
    dr = ImageDraw.Draw(c); dr.text((2, 2), 'Windows ' + n, fill='black'); dr.text((a.width + 32, 2), 'Mac', fill='black')
    c.save(os.path.join(out, n))
    print(n, a.size, b.size)
