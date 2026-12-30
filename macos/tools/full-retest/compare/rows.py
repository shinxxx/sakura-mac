#!/usr/bin/env python3
"""一行ずつ独立した記録（files・prints・analyses・menus・settings・panels）を比べる：rows.py <改之前> <改之后> [幅]
種・手ごとに違う欄を全部数えて、操作の最初の語と欄で分けて出す"""
import sys
from collections import defaultdict


def load(path):
    rows = {}
    for line in open(path, encoding='utf-8', errors='replace', newline='\n'):
        p = line.rstrip('\n').split('\t')
        if len(p) > 3 and p[0].isdigit() and p[1].isdigit():
            rows[(int(p[0]), int(p[1]))] = p[2:]
    return rows


a, b = load(sys.argv[1]), load(sys.argv[2])
width = int(sys.argv[3]) if len(sys.argv) > 3 else 200
both = sorted(set(a) & set(b))
groups = defaultdict(list)
for key in both:
    x, y = a[key], b[key]
    n = max(len(x), len(y))
    x, y = x + [''] * (n - len(x)), y + [''] * (n - len(y))
    diff = tuple(i for i in range(n) if x[i] != y[i])
    if diff:
        groups[(x[0].split(' ')[0], diff)].append((key, x, y))
seeds = {k[0] for k in both}
last = max(seeds, default=0)	# 最後の種は時間切れで途中かもしれない
alone = [k for k in set(a) ^ set(b) if k[0] in seeds and k[0] != last]
print(f'種 {len(seeds)} 行 {len(both)} 違う行 {sum(map(len, groups.values()))}　片方だけの行 {len(alone)}')
for (name, diff), found in sorted(groups.items(), key=lambda t: -len(t[1])):
    print(f'■ {name} 欄 {diff}：{len(found)} 行')
    for key, x, y in found[:4]:
        print('  ', key, x[0][:width])
        for i in diff[:3]:
            print('      ', x[i][:width], '\n     → ', y[i][:width])
