#!/usr/bin/env python3
"""第 79 步：WindowsCompare79N.js（既定の設定）から WindowsCompare79F.js（フリーカーソル）を作る。
79F は頭に「// SAKURA-INI: Common<TAB>bIsFreeCursorMode<TAB>1」を足しただけ（Windows は compare73/apply_ini73.py、
Mac は Step64DumpTests がその設定を入れて実行する）。
使い方: make79.py [--check]（--check は作り直さずに、今の 79F が 79N から作ったものと同じか調べる）"""
import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = os.path.join(HERE, '..', '..', 'app', 'Tests', 'MacroSamples')
HEADER = ('// 第 79 步：フリーカーソル（bIsFreeCursorMode）。macos/tools/compare79/make79.py が WindowsCompare79N.js から作った（手で直さない）\n'
          '// SAKURA-INI: Common\tbIsFreeCursorMode\t1\n')


def main():
    src = open(os.path.join(SAMPLES, 'WindowsCompare79N.js'), encoding='utf-8').read()
    out = os.path.join(SAMPLES, 'WindowsCompare79F.js')
    text = HEADER + src
    if '--check' in sys.argv:
        current = open(out, encoding='utf-8').read() if os.path.exists(out) else ''
        if current != text:
            print('WindowsCompare79F.js is out of date: run macos/tools/compare79/make79.py')
            sys.exit(1)
        return
    with open(out, 'w', encoding='utf-8', newline='') as f:
        f.write(text)


if __name__ == '__main__':
    main()
