#!/usr/bin/env python3
"""第 82 步：Windows 版と Mac 版の対照マクロ（WindowsCompare82*）の結果を比べる。
第 84 步からほかの番号の対照も使う（compare84/compare84.py が prefix を変えて main を呼ぶ）。
使い方: compare82.py <windows の macros/> <mac の macros/> <出力フォルダー>
出力:
  summary.txt       ：マクロごとの項目の数・違いの数
  macro-<名前>.tsv  ：違う項目（名前, windows, mac）
"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'compare64'))
from compare_macro import load  # noqa: E402


def results(root, prefix='WindowsCompare82'):
    out = {}
    if not os.path.isdir(root):
        return out
    for name in sorted(os.listdir(root)):
        path = os.path.join(root, name, name + '.txt')
        if name.startswith(prefix) and os.path.exists(path):
            out[name] = load(path)
    return out


def cell(v):
    return '(なし)' if v is None else v


def main(prefix='WindowsCompare82'):
    win, mac, outdir = results(sys.argv[1], prefix), results(sys.argv[2], prefix), sys.argv[3]
    os.makedirs(outdir, exist_ok=True)
    summary = []
    failed = False
    for name in sorted(set(win) | set(mac)):
        w, m = win.get(name), mac.get(name)
        if w is None or m is None:
            summary.append('%s\t%s' % (name, 'Windows なし' if w is None else 'Mac なし'))
            failed = True
            continue
        # 途中で止まった（中断・エラー）マクロは項目が足りない：違いが少なく見えないように失敗にする
        if len(m) < len(w) * 0.9 or len(w) < len(m) * 0.9:
            summary.append('%s\t項目の数が違う（Windows %d、Mac %d）' % (name, len(w), len(m)))
            failed = True
        rows = ['name\twindows\tmac']
        keys = list(w) + [k for k in m if k not in w]
        for k in keys:
            if w.get(k) != m.get(k):
                rows.append('%s\t%s\t%s' % (k, cell(w.get(k)), cell(m.get(k))))
        with open(os.path.join(outdir, 'macro-%s.tsv' % name), 'w', encoding='utf-8') as f:
            f.write('\n'.join(rows) + '\n')
        summary.append('%s\t%d/%d' % (name, len(rows) - 1, len(keys)))
    with open(os.path.join(outdir, 'summary.txt'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(summary) + '\n')
    print('\n'.join(summary))
    if failed or not win or not mac:
        sys.exit(1)


if __name__ == '__main__':
    main()
