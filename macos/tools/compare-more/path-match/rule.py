# -*- coding: utf-8 -*-
"""公式の Windows で測った 9177 組（win.ps1）から Windows の判定の規則を確かめる。"""
import sys
P = (sys.argv[1] if len(sys.argv) > 1 else '.') + '/'   # pairs.txt（make_pairs.py）と win/result.txt（win.ps1）のあるフォルダー
L = [l.split('\t') for l in open(P + 'pairs.txt', encoding='utf-8').read().split('\n') if l]
w = open(P + 'win/result.txt').read().strip().lstrip('\ufeff')
def u16(s):
    b = s.encode('utf-16-le', 'surrogatepass'); return [chr(b[i] | b[i + 1] << 8) for i in range(0, len(b), 2)]
def up(c):
    r = c.upper(); return r if len(r) == 1 else c
def one(f, s):
    # f, s は UTF-16 の並び
    i = j = 0
    while i < len(f) and j < len(s):
        if s[j] == '*':
            r = s[j + 1:]
            if not r or r == ['.', '*']: return True
            return any(one(f[k:], r) for k in range(i, len(f)))
        if s[j] != '?' and up(s[j]) != up(f[i]): return False
        i += 1; j += 1
    if i < len(f): return False
    r = s[j:]
    return not r or r[0] == '?' and ok_rest(r[1:]) or r == ['*'] or r == ['*', '.', '*']
def ok_rest(r): return RULE(r)
RULE = lambda r: not r
def match(n, spec):
    if spec == '': return True
    return any(one(u16(n), u16(p.lstrip(' '))) for p in spec.split(';'))
def run():
    bad = {}
    n = 0
    for (a, s), x in zip(L, w):
        if ('1' if match(a, s) else '0') != x: bad.setdefault((s, x), []).append(a); n += 1
    return n, bad
for name, r in (('? の後ろは何もないときだけ', lambda r: not r), ('? の後ろが .* でもよい', lambda r: not r or r == ['.', '*'])):
    RULE = r; n, bad = run(); print(name, '違う', n)
    for (s, x), v in list(bad.items())[:14]: print('   ', repr(s), 'Windows=' + x, v[:8])
print(len({s for _, s in L}), sorted({s for _, s in L if '?' in s}))
