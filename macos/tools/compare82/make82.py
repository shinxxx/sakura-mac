#!/usr/bin/env python3
"""第 82 步：WindowsCompare82N.js（既定の設定）から WindowsCompare82F.js（フリーカーソル）を作る。
82F は頭に「// SAKURA-INI: Common<TAB>bIsFreeCursorMode<TAB>1」を足しただけ（Windows は compare73/apply_ini73.py、
Mac は Step64DumpTests がその設定を入れて実行する）。
使い方: make82.py [--check]（--check は作り直さずに、今の 82F が 82N から作ったものと同じか調べる）"""
import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = os.path.join(HERE, '..', '..', 'app', 'Tests', 'MacroSamples')
HEADER = ('// 第 82 步：フリーカーソル（bIsFreeCursorMode）。macos/tools/compare82/make82.py が WindowsCompare82N.js から作った（手で直さない）\n'
          '// SAKURA-INI: Common\tbIsFreeCursorMode\t1\n')


def main():
    src = open(os.path.join(SAMPLES, 'WindowsCompare82N.js'), encoding='utf-8').read()
    out = os.path.join(SAMPLES, 'WindowsCompare82F.js')
    text = HEADER + src
    if '--check' in sys.argv:
        current = open(out, encoding='utf-8').read() if os.path.exists(out) else ''
        if current != text:
            print('WindowsCompare82F.js is out of date: run macos/tools/compare82/make82.py')
            sys.exit(1)
        return
    with open(out, 'w', encoding='utf-8', newline='') as f:
        f.write(text)


if __name__ == '__main__':
    main()
