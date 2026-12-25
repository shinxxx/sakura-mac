#!/usr/bin/env python3
"""バックアップ（U）の結果（files.txt）を比べる。使い方: compare_backup.py <windows の macros/> <mac の macros/> [出す数]。時刻の数字は 0 にそろえる"""
import os, re, sys, collections
win, mac = sys.argv[1:3]; limit = int(sys.argv[3]) if len(sys.argv) > 3 else 40
def load(root, n):
    p = os.path.join(root, n, 'files.txt')
    if not os.path.exists(p): return None
    rows = {}
    for l in open(p, encoding='utf-8').read().split('\n'):
        if '\t' not in l: continue
        name, text = l.split('\t', 1)
        if name.endswith('macro.js') or name == n + '.txt': continue
        rows[re.sub(r'\d{2,}', lambda m: '0' * len(m.group()), name) if re.search(r'20\d\d|\d{4}', name) else name] = text
    return rows
def ini(n): return ' '.join(l.split('\t', 1)[1].strip().replace('\t', '=') for l in open('macros/' + n + '.js', encoding='utf-8') if l.startswith('// SAKURA-INI') and 'bBackUp=' not in l)
same = 0; names = sorted(x for x in os.listdir(win) if x.startswith('WindowsCompareU_'))
for n in names:
    a, b = load(win, n), load(mac, n)
    if a is None or b is None: print('結果がない', n, a is not None, b is not None); continue
    if a == b: same += 1; continue
    t = open('macros/' + n + '.js', encoding='utf-8').read(); pre = re.search(r'var PRE = (.*);', t).group(1); saves = re.search(r'SAVES = (\d+)', t).group(1)
    print('■', n[-3:], ini(n), 'PRE', pre, '保存', saves)
    only = [(k, a[k]) for k in a if k not in b], [(k, b[k]) for k in b if k not in a], [(k, a[k], b[k]) for k in a if k in b and a[k] != b[k]]
    for t, r in zip(('  Win だけ', '  Mac だけ', '  中身が違う'), only):
        if r: print(t, len(r), r[:6])
print('同じ', same, '/', len(names))
