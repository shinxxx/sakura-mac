#!/usr/bin/env python3
"""でたらめな順番の対照（WindowsCompareR_*）の結果を比べる。1 つの並びの中で最初に違った命令だけを数える（その後は状態が違うので意味がない）。
使い方: compare_random.py <windows の macros/> <mac の macros/> <出力 TSV>
出力 TSV：命令, 並び, 前の状態, windows, mac"""
import collections, os, re, sys
win, mac, out = sys.argv[1:4]
def load(root, name):
    p = os.path.join(root, name, name + '.txt')
    if not os.path.exists(p): return None
    seqs = collections.OrderedDict()
    for l in open(p, encoding='utf-8-sig').read().split('\n'):
        l = l.rstrip('\r')
        m = re.match(r'(r\d+\.\d+)\.(\w+)=(.*)$', l)
        if m: seqs.setdefault(m.group(1), []).append((m.group(2), m.group(3)))
    return seqs
rows, total, steps, names = [], 0, 0, sorted(set(os.listdir(win)) & set(os.listdir(mac)))
for name in names:
    a, b = load(win, name), load(mac, name)
    if not a or not b: print('結果がない', name, bool(a), bool(b)); continue
    for key in a:
        total += 1
        if key not in b: rows.append(('(ない)', key, '', '', '')); continue
        doc = ''
        for i, (x, y) in enumerate(zip(a[key], b[key])):
            steps += 1
            if x != y:
                before = a[key][i - 1][1] if i else ''
                rows.append((re.split(r'[( ]', x[1])[0], key + '.' + x[0], before + ' 【' + doc + '】', x[1], y[1])); break
            t = x[1].split(' | ')
            if len(t) > 1 and t[1] not in ('=', 'same'): doc = t[1]
rows.sort()
with open(out, 'w', encoding='utf-8') as f:
    for r in rows: f.write('\t'.join(r) + '\n')
print('マクロ %d 本、並び %d、比べた命令 %d、違う並び %d' % (len(names), total, steps, len(rows)))
for k, n in collections.Counter(r[0] for r in rows).most_common(): print('  %4d  %s' % (n, k))
