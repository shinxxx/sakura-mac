#!/usr/bin/env python3
"""第 92 步：WindowsCompare92H.js（入力補完、既定の設定）から WindowsCompare92HC.js（英大文字小文字を同一視）・
WindowsCompare92HK.js（強調キーワードから補完）を作る。頭に「// SAKURA-INI: Types(n)<TAB>キー<TAB>値」を足しただけ
（テキスト Types(1) と C/C++ Types(2) の両方。Windows は compare73/apply_ini73.py、Mac は Step64DumpTests がその設定を入れて実行する）。
使い方: make92.py [--check]（--check は作り直さずに、今の 92HC・92HK が元から作ったものと同じか調べる）"""
import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = os.path.join(HERE, '..', '..', 'app', 'Tests', 'MacroSamples')
VARIANTS = [('C', 'bHokanLoHiCase', '英大文字小文字を同一視する'), ('K', 'bUseHokanByKeyword', '強調キーワードから補完')]


def header(key, label):
    lines = ['// 第 92 步：入力補完の「%s」を ON にした。macos/tools/compare92/make92.py が WindowsCompare92H.js から作った（手で直さない）' % label]
    for t in (1, 2):
        lines.append('// SAKURA-INI: Types(%d)\t%s\t1' % (t, key))
    return '\n'.join(lines) + '\n'


def main():
    ng = False
    src = open(os.path.join(SAMPLES, 'WindowsCompare92H.js'), encoding='utf-8').read()
    for suffix, key, label in VARIANTS:
        out = os.path.join(SAMPLES, 'WindowsCompare92H%s.js' % suffix)
        text = header(key, label) + src
        if '--check' in sys.argv:
            current = open(out, encoding='utf-8').read() if os.path.exists(out) else ''
            if current != text:
                print('%s is out of date: run macos/tools/compare92/make92.py' % os.path.basename(out))
                ng = True
            continue
        with open(out, 'w', encoding='utf-8', newline='') as f:
            f.write(text)
    if ng:
        sys.exit(1)


if __name__ == '__main__':
    main()
