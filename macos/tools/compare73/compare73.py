#!/usr/bin/env python3
"""第 73 步：Windows 版と Mac 版の対照マクロ（WindowsCompare73*）の結果を比べる。
使い方: compare73.py <windows の macros/> <mac の macros/> <出力フォルダー>
出力:
  summary.txt          ：マクロごとの違いの数
  macro-<名前>.tsv     ：値の違い（設定を変えたマクロ V_* は、既定（V_00base）と同じ違いを除いた、その設定で新しく出た違いだけ）
  effects.tsv          ：設定を変えて結果が変わったか（Windows・Mac それぞれ既定と比べて）が両方で違う項目
"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'compare64'))
from compare_macro import load  # noqa: E402


def results(root):
    out = {}
    if not os.path.isdir(root):
        return out
    for name in sorted(os.listdir(root)):
        path = os.path.join(root, name, name + '.txt')
        if name.startswith('WindowsCompare73') and os.path.exists(path):
            out[name] = load(path)
    return out


def cell(v):
    return '(なし)' if v is None else v


def main():
    win, mac, outdir = results(sys.argv[1]), results(sys.argv[2]), sys.argv[3]
    os.makedirs(outdir, exist_ok=True)
    base = next((n for n in win if n.startswith('WindowsCompare73V_00')), None)
    wb, mb = win.get(base, {}), mac.get(base, {})
    summary = []
    effects = ['variant\tname\twindows（既定→この設定）\tmac（既定→この設定）\t判定']
    for name in sorted(set(win) | set(mac)):
        w, m = win.get(name), mac.get(name)
        if w is None or m is None:
            summary.append('%s\t%s' % (name, 'Windows なし' if w is None else 'Mac なし'))
            continue
        variant = name.startswith('WindowsCompare73V_') and name != base
        rows = ['name\twindows\tmac']
        for k in list(w) + [k for k in m if k not in w]:
            a, b = w.get(k), m.get(k)
            if a == b or k == 'variant':
                continue
            # 既定でも同じ違いなら設定の違いではない
            if variant and wb.get(k) == a and mb.get(k) == b:
                continue
            rows.append('%s\t%s\t%s' % (k, cell(a), cell(b)))
        with open(os.path.join(outdir, 'macro-%s.tsv' % name), 'w', encoding='utf-8') as f:
            f.write('\n'.join(rows) + '\n')
        summary.append('%s\t%d' % (name, len(rows) - 1))
        if not variant or base is None:
            continue
        # 設定の効き目：既定と比べて変わった項目
        for k in list(w) + [k for k in m if k not in w]:
            if k == 'variant':
                continue
            wc = w.get(k) != wb.get(k)
            mc = m.get(k) != mb.get(k)
            if wc == mc:
                continue
            verdict = 'Windows だけ変わる（Mac で効かない）' if wc else 'Mac だけ変わる'
            effects.append('%s\t%s\t%s → %s\t%s → %s\t%s' % (name[len('WindowsCompare73V_'):], k,
                           cell(wb.get(k)), cell(w.get(k)), cell(mb.get(k)), cell(m.get(k)), verdict))
    with open(os.path.join(outdir, 'summary.txt'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(summary) + '\n')
    with open(os.path.join(outdir, 'effects.tsv'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(effects) + '\n')
    print('\n'.join(summary))
    print('effects: %d' % (len(effects) - 1))


if __name__ == '__main__':
    main()
