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
    full, half = set(), set()
    for line in SRC.read_text(encoding='utf-8').splitlines():
        if not line:
            continue
        code, cells = line.split('\t')[:2]
        if cells == '0':
            continue	# 幅 0（結合文字・書式文字）は実際の幅のまま
        (full if cells == '2' else half).add(int(code, 16))
    out = ['// 自動生成（macos/tools/charwidth/make_table.py）。編集しないこと',
           '// ＭＳ ゴシック（原版の既定のフォント）の字：{ 最初, 最後, 桁数 }。表にない字はＭＳ ゴシックにない',
           f'// 全角 {len(full)} 字、半角 {len(half)} 字']
    rows = [(a, b, 2) for a, b in ranges(full)] + [(a, b, 1) for a, b in ranges(half)]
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
