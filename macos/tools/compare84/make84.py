#!/usr/bin/env python3
"""第 84 步：WindowsCompare84N.js（既定の設定）から WindowsCompare84W.js（「先頭（末尾）から再検索」）を作る。
84W は頭に「// SAKURA-INI: Common<TAB>bSearchAll<TAB>1」を足しただけ（Windows は compare73/apply_ini73.py、
Mac は Step64DumpTests がその設定を入れて実行する）。
使い方: make84.py [--check]（--check は作り直さずに、今の 84W が 84N から作ったものと同じか調べる）"""
import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = os.path.join(HERE, '..', '..', 'app', 'Tests', 'MacroSamples')
HEADER = ('// 第 84 步：先頭（末尾）から再検索（bSearchAll）。macos/tools/compare84/make84.py が WindowsCompare84N.js から作った（手で直さない）\n'
          '// SAKURA-INI: Common\tbSearchAll\t1\n')


def main():
    src = open(os.path.join(SAMPLES, 'WindowsCompare84N.js'), encoding='utf-8').read()
    out = os.path.join(SAMPLES, 'WindowsCompare84W.js')
    text = HEADER + src
    if '--check' in sys.argv:
        current = open(out, encoding='utf-8').read() if os.path.exists(out) else ''
        if current != text:
            print('WindowsCompare84W.js is out of date: run macos/tools/compare84/make84.py')
            sys.exit(1)
        return
    with open(out, 'w', encoding='utf-8', newline='') as f:
        f.write(text)


if __name__ == '__main__':
    main()
