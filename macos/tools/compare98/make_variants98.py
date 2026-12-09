#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
"""第 98 步：スマートインデントの対照マクロを設定ごとに作る（作り方は compare73/make_variants73.py と同じ）。
probe98.js（ひな形）の頭に「// SAKURA-INI: 節<TAB>キー<TAB>値」を入れて
app/Tests/MacroSamples/WindowsCompare98I_<番号><名前>.js に書く。
Windows（compare98-windows）は compare73/apply_ini73.py で windows-default.ini にこの設定を入れた sakura.ini を作って実行、
Mac（Step64DumpTests.testMacros）は EditorCore.setCommonSetting で入れて実行する。
使い方: make_variants98.py（リポジトリのどこからでも）"""
import os, glob

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = os.path.join(HERE, '..', '..', 'app', 'Tests', 'MacroSamples')
CPP = 'Types(2)'

# 名前、設定（節、キー、値）の一覧、何を見るか
VARIANTS = [
    ('Base', [], '既定'),
    ('InsSpace', [(CPP, 'bInsSpace', '1')], 'スペースの挿入（追加のインデントも空白）'),
    ('IgnoreOff', [(CPP, 'bIndentCppStringIgnore', '0'), (CPP, 'bIndentCppCommentIgnore', '0')], '文字列・コメントの括弧も数える'),
    ('UndoSep', [(CPP, 'bIndentCppUndoSep', '1')], 'キー入力とインデントを別の取り消しにする'),
]


def main():
    for old in glob.glob(os.path.join(SAMPLES, 'WindowsCompare98I_*.js')):
        os.remove(old)
    body = open(os.path.join(HERE, 'probe98.js'), encoding='utf-8').read()
    for i, (name, items, title) in enumerate(VARIANTS):
        head = '// 第 98 步：%s（%s）。macos/tools/compare98/make_variants98.py が probe98.js から作った（手で直さない）\n' % (name, title)
        for section, key, value in items:
            head += '// SAKURA-INI: %s\t%s\t%s\n' % (section, key, value)
        path = os.path.join(SAMPLES, 'WindowsCompare98I_%d%s.js' % (i, name))
        with open(path, 'w', encoding='utf-8', newline='\n') as f:
            f.write(head + body)
        print(path)


if __name__ == '__main__':
    main()
