#!/usr/bin/env python3
"""比较两份随机操作的记录（CompareTests）：traces.py <改之前> <改之后> [--only 栏] [--list 操作的一部分] [--skip 正则]
每个种子只看第一次不同（以后的不同是连锁的）。栏：1 字 2 位置 3 画面 4 残り 5 ほか 6 返り値"""
import re, sys
from collections import defaultdict
NAMES = ['', '字', '位置', '画面', '残り', 'ほか', '返り値']
def load(path):
    cases = defaultdict(dict)
    for line in open(path, encoding='utf-8', errors='replace', newline='\n'):
        p = line.rstrip('\n').split('\t')
        if len(p) < 4: continue
        cases[int(p[0])][int(p[1])] = p[2:]
    return cases
args = sys.argv[1:]
def opt(name, default=None):
    if name in args:
        i = args.index(name); v = args[i + 1]; del args[i:i + 2]; return v
    return default
only, listed, skip, width = opt('--only'), opt('--list'), opt('--skip'), int(opt('--width', '260'))
a, b = load(args[0]), load(args[1])
seeds = sorted(set(a) & set(b)); steps = sum(len(b[s]) for s in seeds)
groups, first = defaultdict(list), {}
left_a = left_b = 0
for s in seeds:
    seen = set()
    for i in sorted(set(a[s]) | set(b[s])):
        x, y = a[s].get(i), b[s].get(i)
        if x is None or y is None:
            if 'logic' not in seen: groups[('手の数', (y or x)[0][:18])].append((s, i, str(x)[:width], str(y)[:width]))
            break
        if x[0] != y[0]: groups[('手が違う', x[0][:18])].append((s, i, x[0], y[0])); break
        diff = [k for k in range(1, max(len(x), len(y))) if (x[k] if k < len(x) else '') != (y[k] if k < len(y) else '')]
        if only: diff = [k for k in diff if str(k) in only]
        logic = [k for k in diff if k not in (3, 4)]
        op = x[0].split(' ')
        name = ' '.join(op[:2]) if op[0] in ('命令', '移動', '変換') else x[0].split('(')[0].split(' ')[0]
        if logic and 'logic' not in seen:
            seen.add('logic'); k = logic[0]
            groups[(NAMES[k], name)].append((s, i, x[0][:120], x[k][:width] + '\n         → ' + y[k][:width])); break
        if 3 in diff and 'pic' not in seen: seen.add('pic'); groups[('画面だけ', name)].append((s, i, x[0][:120], ''))
        if 4 in diff and 'left' not in seen: seen.add('left'); groups[('残りだけ', name)].append((s, i, x[0][:120], x[4][:120] + ' → ' + y[4][:120]))
for f, d in ((0, a), (1, b)):
    n = defaultdict(int); ex = {}
    for s in d:
        for i, x in sorted(d[s].items()):
            if len(x) > 4 and x[4] not in ('0', '-', ''): n[x[0].split(' ')[0]] += 1; ex.setdefault(x[0].split(' ')[0], (s, i, x[0][:80], x[4][:100])); break
    print(['改之前', '改之后'][f], '描き直しの漏れがある種', sum(n.values()), list(ex.values())[:8])
print('種', len(seeds), '手', steps, '違う種', len({t[0] for v in groups.values() for t in v}))
for (field, name), v in sorted(groups.items(), key=lambda t: -len(t[1])):
    if skip and re.search(skip, field + ' ' + name): continue
    if listed is None: print(f'{len(v):5} {field:6} {name}   例 {[(t[0], t[1]) for t in v[:4]]}')
    elif listed in field + ' ' + name:
        for t in v[:12]: print(f'[{field} {name}] 種 {t[0]} 手 {t[1]} {t[2]}\n         {t[3]}')
