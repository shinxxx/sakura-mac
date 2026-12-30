#!/usr/bin/env python3
"""把几组测试按用时平均分成几份（一台机器跑一份）：shard.py <组,组…> <第几份（0 开始）> <一共几份>  → 一行，空格隔开的测试名
用时在 lists/minutes.tsv（没有记录的当 2 分钟）。每一份里的顺序和 lists/ 里相同"""
import os
import sys

lists = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, 'lists')


def lines(name):
    with open(os.path.join(lists, name), encoding='utf-8') as f:
        return [s.strip() for s in f if s.strip() and not s.startswith('#')]


groups, index, count = sys.argv[1].split(','), int(sys.argv[2]), int(sys.argv[3])
minutes = {n: float(m) for n, m in (s.split('\t') for s in lines('minutes.tsv'))}
tests = [t for g in groups for t in lines(g + '.txt')]
load, mine = [0.0] * count, set()
for cost, order in sorted(((minutes.get(t.split('@')[0].split('/')[-1], 2.0), i) for i, t in enumerate(tests)), key=lambda x: (-x[0], x[1])):
    least = load.index(min(load))
    load[least] += cost
    if least == index:
        mine.add(order)
print(' '.join(t for i, t in enumerate(tests) if i in mine))
print(f'第 {index} 份：{len(mine)} 个，约 {load[index]:.0f} 分（各份 {[round(m) for m in load]}）', file=sys.stderr)
