#!/usr/bin/env python3
"""同じマクロ（R：でたらめな順番、V：打鍵）の Windows 版・直す前の Mac 版・直したあとの Mac 版の結果を並べて、
直った違いと、かえって悪くなった違いを出す（編集・移動・選択の命令を直したときの退行の検査）。

使い方:
  compare_three.py <windows> <前の macros/> <今の macros/>                      数だけ
  compare_three.py <windows> <前の macros/> <今の macros/> 悪くなった [出す数]     その種類の並び（違う命令と、その前の 3 命令）
  compare_three.py <windows> <前の macros/> <今の macros/> r101.22 …            その並びの全部の命令
  compare_three.py <windows> <前の macros/> <今の macros/> まだ違う [飛ばす命令 …]  今の Mac 版がまだ Windows 版と違う並び

<windows> は macros/ のフォルダーか、保存してある windows-reference/*.tar.xz。1 つの並びの中で最初に違った命令だけを見る。
"""
import collections, io, os, re, sys, tarfile


def parse(text):
    seqs = collections.OrderedDict()
    for line in text.lstrip('\ufeff').split('\n'):
        m = re.match(r'([rv]\d+\.\d+)\.(\w+)=(.*)$', line.rstrip('\r'))
        if m: seqs.setdefault(m[1], []).append((m[2], m[3]))
    return seqs


def load(root):
    """並びの名前 → [(何番目, 命令と結果)]"""
    out = collections.OrderedDict()
    if os.path.isfile(root):
        with tarfile.open(root) as t:
            for m in sorted((m for m in t if m.isfile() and os.path.basename(m.name).startswith('WindowsCompare')), key=lambda m: m.name):
                out.update(parse(io.TextIOWrapper(t.extractfile(m), encoding='utf-8').read()))
        return out
    for name in sorted(os.listdir(root)):
        p = os.path.join(root, name, name + '.txt')
        if os.path.exists(p): out.update(parse(open(p, encoding='utf-8').read()))
    return out


def first(a, b):
    """最初に違う所（同じなら None）"""
    for i, (x, y) in enumerate(zip(a, b)):
        if x != y: return i
    return None if len(a) == len(b) else min(len(a), len(b))


def kind(w, o, n):
    a, b = first(w, o), first(w, n)
    if b is None: return 'ずっと同じ' if a is None else '直った'
    if a is None: return '悪くなった'
    if a != b: return '違う所が後ろになった' if b > a else '違う所が前になった'
    return 'まえと同じ所で違う' if a < len(o) and b < len(n) and o[a] == n[b] else '同じ所で結果が変わった'


def command(step): return re.split(r'[( ]', step[1])[0]


def main():
    if len(sys.argv) < 4: sys.exit(__doc__)
    win, old, new = map(load, sys.argv[1:4]); rest = sys.argv[4:]
    if rest and re.match(r'[rv]\d+\.\d+$', rest[0]):
        for k in rest:
            print('■', k)
            for i, step in enumerate(win[k]):
                print('  %-3s %s' % step)
                for title, side in (('前', old), ('今', new)):
                    if i < len(side[k]) and side[k][i] != step: print('      %s  %s' % (title, side[k][i][1]))
        return
    left = rest and rest[0] == 'まだ違う'; skip = set(rest[1:]) if left else set()
    limit = int(rest[1]) if len(rest) > 1 and not left else 10
    count, where, shown = collections.Counter(), collections.Counter(), 0
    for k, w in win.items():
        if k not in old or k not in new: count['結果がない'] += 1; continue
        t = kind(w, old[k], new[k]); count[t] += 1; b = first(w, new[k])
        if b is None or b >= len(w): continue
        if t in ('悪くなった', '違う所が前になった', '同じ所で結果が変わった'): where[t + ' ' + command(w[b])] += 1
        if not (left and command(w[b]) not in skip or rest and t == rest[0]) or (not left and shown >= limit): continue
        shown += 1; print('■ %s（%s） %s' % (k, t, w[0][1]))
        for step in w[max(1, b - 3):b]: print('    %-3s %s' % step)
        for title, side in (('W ', w), ('前', old[k]), ('今', new[k])):
            if b < len(side): print('  %s %-3s %s' % ((title,) + side[b]))
    print(dict(count))
    for name, n in where.most_common(): print('  %4d %s' % (n, name))


main()
