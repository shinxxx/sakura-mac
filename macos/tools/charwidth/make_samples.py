#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
#
# 字宽对照（2026-12-01）用的字的一览 macos/app/Tests/CharWidthSamples/chars.txt を作る。
# Windows（CI の charwidth-windows）でＭＳ ゴシックの幅を測り、Mac 版（DefaultFontTests）の桁と比べる。
#   - 日文 Windows 字符集（CP932）の 2 バイト文字すべて（私用領域を除く）
#   - 带符号的拉丁字母等（U+00A0–U+024F）、希腊・俄文字母（U+0370–U+04FF）
#   - 中文 GBK（GB2312 の記号の区 A1–A9）・Big5（記号 A1–A3）の記号
#   - 韩文（谚文字母・音节的一部分）、emoji の一部分
# 用法: python3 make_samples.py [--check]
import sys
from pathlib import Path

OUT = Path(__file__).resolve().parents[2] / 'app/Tests/CharWidthSamples/chars.txt'


def encodes(c, codec, lead=None):
    try:
        b = c.encode(codec)
    except UnicodeEncodeError:
        return False
    return len(b) == 2 and (lead is None or b[0] in lead)


def samples():
    chars = set()
    for cp in range(0x80, 0x10000):
        if 0xD800 <= cp <= 0xF8FF:
            continue
        c = chr(cp)
        if encodes(c, 'cp932'):
            chars.add(cp)
        if encodes(c, 'gb2312', range(0xA1, 0xAA)) or encodes(c, 'big5', range(0xA1, 0xA4)):
            chars.add(cp)
    chars.update(range(0xA0, 0x250))
    chars.update(range(0x370, 0x500))
    chars.update(range(0x3131, 0x3164))
    chars.update(range(0xAC00, 0xAC00 + 0x100))
    chars.update([0xD55C, 0xAE00])
    chars.update([0x2600, 0x2601, 0x263A, 0x2614, 0x26A0, 0x2705, 0x2714, 0x2728, 0x2764, 0x231A])
    chars.update(range(0x1F600, 0x1F610))
    chars.update([0x1F338, 0x1F363, 0x1F44D, 0x1F680, 0x1F914])
    return sorted(chars)


def main():
    text = ''.join(f'{cp:04X}\n' for cp in samples())
    if '--check' in sys.argv:
        if OUT.read_text(encoding='utf-8') != text:
            sys.exit(f'{OUT} is stale: run make_samples.py')
        return
    OUT.write_text(text, encoding='utf-8', newline='\n')
    print(len(text.splitlines()), 'chars')


if __name__ == '__main__':
    main()
