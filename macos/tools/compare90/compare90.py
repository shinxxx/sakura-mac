#!/usr/bin/env python3
"""第 90 步：Windows 版と Mac 版の対照マクロ（WindowsCompare90*：TSV・CSV モードとレイアウトの変更）の結果を比べる（比べ方は compare82/compare82.py と同じ）。
使い方: compare90.py <windows の macros/> <mac の macros/> <出力フォルダー>
出力:
  summary.txt       ：マクロごとの項目の数・違いの数
  macro-<名前>.tsv  ：違う項目（名前, windows, mac）
"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'compare82'))
from compare82 import main  # noqa: E402

if __name__ == '__main__':
    main('WindowsCompare90')
