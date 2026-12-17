#!/usr/bin/env python3
"""Sakura Note 的 App 图标（2026-12-17：自己画的图标。原版的图标不用在 App 的图标里：App 审核指南 4.1(c)）。

图案（ART）：32×32 的点阵画，樱花粉的底上一张折了角的纸（灰色的字的行、第一行是深粉色），
是这个文件里一格一格画的，不取自原版的图标（用户 2026-12-17：要点阵的颗粒感、不要花）。
和以前一样按整数倍（20 倍）放大，不模糊，保持点阵的样子，
放在 macOS 图标规格的圆角方块上（1024 画布里 824×824、四周留 100 的透明边，和 Apple 的图标模板相同），再缩小出各个尺寸。

  python3 macos/tools/icon/make_app_icon.py           生成 macos/app/Resources/Assets.xcassets/AppIcon.appiconset
  python3 macos/tools/icon/make_app_icon.py --check   只检查仓库里的图标和生成结果相同（CI 用）

只用 Python 标准库（CI 的 macOS 上没有 Pillow）。圆角的顶点先取整到 1/16 像素再画：
sin・cos 在不同的系统上可能差最后一位，取整以后画出来的像素相同（--check 在 CI 的 macOS 和 Linux 上结果一样）。
"""
import json
import math
import os
import struct
import sys
import zlib

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT = os.path.join(ROOT, "macos", "app", "Resources", "Assets.xcassets", "AppIcon.appiconset")

CANVAS = 1024
BODY = 824            # 圆角方块的边长（Apple 的 macOS 图标模板）
MARGIN = (CANVAS - BODY) // 2
RADIUS = 185          # 圆角半径（同上）
SCALE = 20            # 32×32 的图案放大 20 倍 = 640×640，放在方块中央
SS = 4                # 圆角的竖方向的次采样（横方向按覆盖的宽度算，是精确的）
TOP = (255, 214, 226)       # 底色：上（樱花的粉色）
BOTTOM = (240, 128, 166)    # 底色：下

# 点阵画的颜色
PALETTE = {
    "K": (40, 40, 48),       # 纸的轮廓
    "W": (255, 255, 255),    # 纸
    "g": (188, 192, 200),    # 字的行
    "s": (120, 124, 134),    # 纸的影子
    "o": (176, 24, 84),      # 第一行（深粉色）
    "p": (255, 190, 210),    # 折角的背面（粉色）
}

# 32×32 的点阵画（"." 是透明）
ART = [
    "................................",
    "................................",
    "......KKKKKKKKKKKKKKK...........",
    "......KWWWWWWWWWWWWWKK..........",
    "......KWWWWWWWWWWWWWKpK.........",
    "......KWWWWWWWWWWWWWKppK........",
    "......KWWWWWWWWWWWWWKpppK.......",
    "......KWWWWWWWWWWWWWKKKKKKs.....",
    "......KWWooooooooWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWggggggggggggggWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWggggggggggggggWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWggggggggggggWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWggggggggggggggWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWgggggggWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KWWWWWWWWWWWWWWWWWWKs.....",
    "......KKKKKKKKKKKKKKKKKKKKs.....",
    ".......ssssssssssssssssssss.....",
    "................................",
]

# (文件名, 像素, 在 Contents.json 里的 size, scale)
SIZES = [
    ("icon_16x16.png", 16, "16x16", "1x"),
    ("icon_16x16@2x.png", 32, "16x16", "2x"),
    ("icon_32x32.png", 32, "32x32", "1x"),
    ("icon_32x32@2x.png", 64, "32x32", "2x"),
    ("icon_128x128.png", 128, "128x128", "1x"),
    ("icon_128x128@2x.png", 256, "128x128", "2x"),
    ("icon_256x256.png", 256, "256x256", "1x"),
    ("icon_256x256@2x.png", 512, "256x256", "2x"),
    ("icon_512x512.png", 512, "512x512", "1x"),
    ("icon_512x512@2x.png", 1024, "512x512", "2x"),
]


def q(v):
    """取整到 1/16 像素（见文件开头的说明）。"""
    return round(v * 16) / 16


def rounded_rect(lo, hi, radius, steps=48):
    """圆角方块的多边形。"""
    pts = []
    for cx, cy, start in ((hi - radius, lo + radius, -90), (hi - radius, hi - radius, 0),
                          (lo + radius, hi - radius, 90), (lo + radius, lo + radius, 180)):
        for i in range(steps + 1):
            a = math.radians(start + 90 * i / steps)
            pts.append((q(cx + radius * math.cos(a)), q(cy + radius * math.sin(a))))
    return pts


def coverage(polygon):
    """多边形盖住每个像素的比例（CANVAS×CANVAS 的 list，0〜1）。扫描线：竖方向 SS 条，横方向按盖住的宽度。"""
    cov = [[0.0] * CANVAS for _ in range(CANVAS)]
    n = len(polygon)
    edges = []
    for i in range(n):
        (x0, y0), (x1, y1) = polygon[i], polygon[(i + 1) % n]
        if y0 == y1:
            continue
        if y0 > y1:
            x0, y0, x1, y1 = x1, y1, x0, y0
        edges.append((y0, y1, x0, (x1 - x0) / (y1 - y0)))
    if not edges:
        return cov
    top = max(0, int(min(e[0] for e in edges)))
    bottom = min(CANVAS, int(max(e[1] for e in edges)) + 1)
    weight = 1.0 / SS
    for py in range(top, bottom):
        row = cov[py]
        for k in range(SS):
            y = py + (k + 0.5) / SS
            xs = sorted(x0 + (y - y0) * slope for y0, y1, x0, slope in edges if y0 <= y < y1)
            for j in range(0, len(xs) - 1, 2):
                a, b = max(xs[j], 0.0), min(xs[j + 1], float(CANVAS))
                if b <= a:
                    continue
                ia, ib = int(a), int(b)
                if ia == ib:
                    row[ia] += (b - a) * weight
                    continue
                row[ia] += (ia + 1 - a) * weight
                for px in range(ia + 1, ib):
                    row[px] += weight
                if ib < CANVAS:
                    row[ib] += (b - ib) * weight
    return cov


def render_master():
    """1024×1024 的 RGBA（普通的 RGBA，浮点）。"""
    assert len(ART) == 32 and all(len(r) == 32 for r in ART), "ART 应该是 32×32"
    body = coverage(rounded_rect(MARGIN, MARGIN + BODY, RADIUS))
    off = (CANVAS - 32 * SCALE) // 2
    img = []
    for y in range(CANVAS):
        t = min(max((y - MARGIN) / BODY, 0.0), 1.0)
        bg = tuple(TOP[i] + (BOTTOM[i] - TOP[i]) * t for i in range(3))
        brow = body[y]
        ay = (y - off) // SCALE
        art_row = ART[ay] if 0 <= ay < 32 else None
        row = []
        for x in range(CANVAS):
            a = brow[x]
            if a <= 0:
                row.append((0.0, 0.0, 0.0, 0.0))
                continue
            rgb = bg
            ax = (x - off) // SCALE
            if art_row is not None and 0 <= ax < 32 and art_row[ax] != ".":
                rgb = PALETTE[art_row[ax]]
            row.append(rgb + (min(a, 1.0) * 255,))
        img.append(row)
    return img


def downsample(img, size):
    """面积平均缩小（按 alpha 加权，边缘不发黑）。"""
    f = CANVAS // size
    out = []
    for y in range(size):
        row = []
        for x in range(size):
            sr = sg = sb = sa = 0.0
            for yy in range(y * f, (y + 1) * f):
                line = img[yy]
                for xx in range(x * f, (x + 1) * f):
                    r, g, b, a = line[xx]
                    sr += r * a
                    sg += g * a
                    sb += b * a
                    sa += a
            if sa:
                px = (round(sr / sa), round(sg / sa), round(sb / sa), round(sa / (f * f)))
            else:
                px = (0, 0, 0, 0)
            row.append(px)
        out.append(row)
    return out


def png_bytes(pixels):
    h = len(pixels)
    w = len(pixels[0])
    raw = bytearray()
    for row in pixels:
        raw.append(0)
        for r, g, b, a in row:
            raw += bytes((r, g, b, a))

    def chunk(kind, body):
        c = struct.pack(">I", len(body)) + kind + body
        return c + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")


def contents_json():
    images = [{"filename": f, "idiom": "mac", "scale": s, "size": sz} for f, _, sz, s in SIZES]
    return json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n"


def build():
    master = render_master()
    files = {}
    cache = {}
    for name, px, _, _ in SIZES:
        if px not in cache:
            if px == CANVAS:
                cache[px] = png_bytes([[tuple(int(round(c)) for c in p) for p in row] for row in master])
            else:
                cache[px] = png_bytes(downsample(master, px))
        files[name] = cache[px]
    files["Contents.json"] = contents_json().encode()
    return files


def png_pixels(data):
    """PNG 的 IHDR 和解压后的像素数据（不同的 zlib 压缩结果可能不同，比较时只比像素）。"""
    if not data.startswith(b"\x89PNG"):
        return data
    pos, ihdr, idat = 8, b"", b""
    while pos < len(data):
        n = struct.unpack_from(">I", data, pos)[0]
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + n]
        if kind == b"IHDR":
            ihdr = body
        elif kind == b"IDAT":
            idat += body
        pos += 12 + n
    return ihdr + zlib.decompress(idat)


def main():
    check = "--check" in sys.argv[1:]
    files = build()
    catalog = os.path.dirname(OUT)
    catalog_json = json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n"
    expected = {os.path.join(OUT, k): v for k, v in files.items()}
    expected[os.path.join(catalog, "Contents.json")] = catalog_json.encode()
    if check:
        bad = [p for p, v in expected.items()
               if not os.path.exists(p) or png_pixels(open(p, "rb").read()) != png_pixels(v)]
        extra = [os.path.join(OUT, f) for f in os.listdir(OUT) if os.path.join(OUT, f) not in expected] if os.path.isdir(OUT) else []
        for p in bad:
            print(f"与生成结果不同：{os.path.relpath(p, ROOT)}")
        for p in extra:
            print(f"多余的文件：{os.path.relpath(p, ROOT)}")
        if bad or extra:
            print("请运行 python3 macos/tools/icon/make_app_icon.py 重新生成")
            return 1
        print(f"App 图标与生成结果相同（{len(SIZES)} 个尺寸）")
        return 0
    os.makedirs(OUT, exist_ok=True)
    for p, v in expected.items():
        with open(p, "wb") as fp:
            fp.write(v)
    print(f"已生成 {os.path.relpath(OUT, ROOT)}（{len(SIZES)} 个尺寸）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
