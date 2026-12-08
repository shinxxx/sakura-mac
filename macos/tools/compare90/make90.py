#!/usr/bin/env python3
"""第 90 步：WindowsCompare90N.js（TSV モードなし）から WindowsCompare90T.js（TSV モード）・WindowsCompare90C.js（CSV モード）を作る。
頭に「// SAKURA-INI: Types(1)<TAB>nInts<TAB>…」（テキストのタイプの nInts の 12 番目＝TSV モード。ほかは既定の値）を足しただけ
（Windows は compare73/apply_ini73.py、Mac は Step64DumpTests がその設定を入れて実行する）。
使い方: make90.py [--check]（--check は作り直さずに、今の 90T・90C が 90N から作ったものと同じか調べる）"""
import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = os.path.join(HERE, '..', '..', 'app', 'Tests', 'MacroSamples')
# 既定の [Types(1)] nInts（compare69/windows-default.ini）の最後（TSV モード）だけ変える
VARIANTS = [('T', 1, 'TSV モード'), ('C', 2, 'CSV モード')]


def header(mode, label):
    return ('// 第 90 步：%s。macos/tools/compare90/make90.py が WindowsCompare90N.js から作った（手で直さない）\n'
            '// SAKURA-INI: Types(1)\tnInts\t1,120,0,4,-1,-1,0,1,1,0,0,%d\n') % (label, mode)


def main():
    src = open(os.path.join(SAMPLES, 'WindowsCompare90N.js'), encoding='utf-8').read()
    ng = False
    for suffix, mode, label in VARIANTS:
        out = os.path.join(SAMPLES, 'WindowsCompare90%s.js' % suffix)
        text = header(mode, label) + src
        if '--check' in sys.argv:
            current = open(out, encoding='utf-8').read() if os.path.exists(out) else ''
            if current != text:
                print('%s is out of date: run macos/tools/compare90/make90.py' % os.path.basename(out))
                ng = True
            continue
        with open(out, 'w', encoding='utf-8', newline='') as f:
            f.write(text)
    if ng:
        sys.exit(1)


if __name__ == '__main__':
    main()
