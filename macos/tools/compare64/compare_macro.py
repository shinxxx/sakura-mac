#!/usr/bin/env python3
"""第 64 步：マクロの結果（macros/<名前>/<名前>.txt）を Windows 版と Mac 版で比べる。
各行は「名前=値」（同じ名前が何度も出るときは出た順に番号を付けて対にする）、dialog= と file= の行も同じ。
使い方: compare_macro.py <windows .txt> <mac .txt>  → TSV（名前, windows, mac）"""
import sys, collections

def load(path):
    d = collections.OrderedDict()
    seen = collections.Counter()
    for line in open(path, encoding='utf-8-sig'):
        line = line.rstrip('\r\n')
        if not line:
            continue
        if line.startswith('file='):
            name, _, rest = line[5:].partition(' ')
            key, value = 'file=' + name, rest
        else:
            key, sep, value = line.partition('=')
            if not sep:
                key, value = '(text)', line
        seen[key] += 1
        if seen[key] > 1:
            key = '%s#%d' % (key, seen[key])
        d[key] = value
    return d

def main():
    w, m = load(sys.argv[1]), load(sys.argv[2])
    same = 0
    print('name\twindows\tmac')
    for k in list(w) + [k for k in m if k not in w]:
        a, b = w.get(k), m.get(k)
        if a == b:
            same += 1
            continue
        print('%s\t%s\t%s' % (k, '(なし)' if a is None else a, '(なし)' if b is None else b))
    print('# same=%d diff=%d' % (same, len(set(w) | set(m)) - same), file=sys.stderr)


if __name__ == '__main__':
    main()
