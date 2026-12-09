#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
#
# 原版の既定のフォント「ＭＳ ゴシック」で全角（2 桁）の字の表 macos/bridge/src/MSGothicFullWidth.inc を作る（2026-12-01）。
# 元のデータは Windows で測った macos/app/Tests/CharWidthSamples/expected/msgothic.txt（CI の charwidth-windows）。
# EditorBridge.mm の MeasureWithCoreText が同梱の更紗黒体の幅をこの表に合わせる。
# 用法: python3 make_table.py [--check]
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'app/Tests/CharWidthSamples/expected/msgothic.txt'
# 第 76 步：ＭＳ ゴシックにない字も原版は代わりのフォントで測って桁を決める（例 U+01C5 は 2 桁）
MISSING = ROOT / 'app/Tests/CharWidthSamples/expected/msgothic-missing.txt'
# 第 101 步：制御文字（U+0001–U+001F（TAB・LF・CR を除く）・U+007F–U+009F）も原版は同じ測り方で桁を決める（U+0001 は全角近い幅）
CONTROL = ROOT / 'app/Tests/CharWidthSamples/expected/msgothic-control.txt'
OUT = ROOT / 'bridge/src/MSGothicFullWidth.inc'


def ranges(codes):
    result = []
    for c in sorted(codes):
        if result and result[-1][1] == c - 1:
            result[-1][1] = c
        else:
            result.append([c, c])
    return result


def generate():
    full, half, zero = set(), set(), set()
    lines = (SRC.read_text(encoding='utf-8').splitlines() + MISSING.read_text(encoding='utf-8').splitlines()
             + CONTROL.read_text(encoding='utf-8').splitlines())
    for line in lines:
        if not line:
            continue
        code, cells = line.split('\t')[:2]
        {'2': full, '1': half, '0': zero}[cells].add(int(code, 16))
    out = ['// 自動生成（macos/tools/charwidth/make_table.py）。編集しないこと',
           '// ＭＳ ゴシック（原版の既定のフォント）で表示した字（ＭＳ ゴシックにない字は Windows の代わりのフォント）：{ 最初, 最後, 桁数（幅 0 は 0） }。表にない字は Windows で測っていない',
           f'// 全角 {len(full)} 字、半角 {len(half)} 字、幅 0 {len(zero)} 字']
    rows = [(a, b, 2) for a, b in ranges(full)] + [(a, b, 1) for a, b in ranges(half)] + [(a, b, 0) for a, b in ranges(zero)]
    for a, b, n in sorted(rows):
        out.append(f'{{ 0x{a:04X}, 0x{b:04X}, {n} }},')
    return '\n'.join(out) + '\n'


def main():
    text = generate()
    if '--check' in sys.argv:
        if not OUT.exists() or OUT.read_text(encoding='utf-8') != text:
            sys.exit(f'{OUT} is stale: run macos/tools/charwidth/make_table.py')
        return
    OUT.write_text(text, encoding='utf-8', newline='\n')
    print(OUT, len(text.splitlines()) - 3, 'ranges')


if __name__ == '__main__':
    main()
