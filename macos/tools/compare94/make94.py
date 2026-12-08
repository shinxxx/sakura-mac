#!/usr/bin/env python3
"""第 94 步：WindowsCompare94F.js（次・前の関数リストマーク、既定の設定）から WindowsCompare94FA.js（「先頭（末尾）から再検索する」を ON）を作る。
頭に「// SAKURA-INI: Common<TAB>bSearchAll<TAB>1」を足しただけ（Windows は compare73/apply_ini73.py、Mac は Step64DumpTests がその設定を入れて実行する）。
使い方: make94.py [--check]（--check は作り直さずに、今の 94FA が元から作ったものと同じか調べる）"""
import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = os.path.join(HERE, '..', '..', 'app', 'Tests', 'MacroSamples')
HEADER = ('// 第 94 步：「先頭（末尾）から再検索する」を ON にした。macos/tools/compare94/make94.py が WindowsCompare94F.js から作った（手で直さない）\n'
          '// SAKURA-INI: Common\tbSearchAll\t1\n')


def main():
    src = open(os.path.join(SAMPLES, 'WindowsCompare94F.js'), encoding='utf-8').read()
    out = os.path.join(SAMPLES, 'WindowsCompare94FA.js')
    text = HEADER + src
    if '--check' in sys.argv:
        current = open(out, encoding='utf-8').read() if os.path.exists(out) else ''
        if current != text:
            print('%s is out of date: run macos/tools/compare94/make94.py' % os.path.basename(out))
            sys.exit(1)
        return
    with open(out, 'w', encoding='utf-8', newline='') as f:
        f.write(text)


if __name__ == '__main__':
    main()
