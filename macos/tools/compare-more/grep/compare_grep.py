# -*- coding: utf-8 -*-
"""Grep の出力（win/<マクロ>/ と mac/<マクロ>/）を比べる。読めない字（U+FFFD）を含む行は ASCII の字だけを比べる（.NET Framework と Python で U+FFFD の数え方が違うため）"""
import difflib, os, sys
def read(p, slash=False):
    if not os.path.exists(p): return None
    t = open(p, 'rb').read().decode('utf-8', 'replace')
    if slash: t = t.replace('\\', '/')
    return t.replace('\r\n', '<CRLF>\n').replace('\r', '<CR>\n').split('\n')
asc = lambda l: ''.join(c for c in l if c < '\x80')
tot = same = soft = 0
for s in (sys.argv[1:] or sorted(os.listdir('win'))):
    n = 0
    for l in open('d%s/cases.txt' % s, encoding='utf-8'):
        c = l.rstrip('\n').split('\t'); tot += 1
        w, m = read('win/%s/result/%s.txt' % (s, c[0])), read('mac/%s/%s.txt' % (s, c[0]), True)
        if w is None or m is None: n += 1; print('===', c[0], '結果のファイルがない（Windows・Mac）', w is None, m is None); continue
        if w == m: same += 1; continue
        if len(w) == len(m):
            left = [(a, b) for a, b in zip(w, m) if a != b and not (('\ufffd' in a or '\ufffd' in b) and asc(a) == asc(b))]
            if not left: soft += 1; continue
        n += 1
        print('===', c[0], ' | '.join(c[1:]))
        for d in list(difflib.unified_diff(w, m, 'windows', 'mac', n=0))[2:16]: print('    ', ''.join(x if x.isprintable() else '<%X>' % ord(x) for x in d.rstrip('\n'))[:220])
    print('種', s, '残り', n)
print('全部', tot, '同じ', same, '読めない字の数え方だけ', soft)
