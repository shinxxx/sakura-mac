#!/usr/bin/env python3
"""第 100 步：Windows 版と Mac 版の対照マクロ（WindowsCompare100*：入力の通り道（Char・CharIme・InsText）・特別な文字の上の編集）の結果を比べる
（比べ方は compare82/compare82.py と同じ）。Mac 版の結果にだけある「file=」の行（マクロが %OUT% に保存したファイル）は比べない。
使い方: compare100.py <windows の macros/> <mac の macros/> <出力フォルダー>
出力:
  summary.txt       ：マクロごとの項目の数・違いの数
  macro-<名前>.tsv  ：違う項目（名前, windows, mac）
"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'compare82'))
import compare82  # noqa: E402

_load = compare82.load


def load(path):
    data = _load(path)
    return {k: v for k, v in data.items() if not k.startswith('file=')}


compare82.load = load

if __name__ == '__main__':
    compare82.main('WindowsCompare100')
