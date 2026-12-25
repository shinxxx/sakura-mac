#!/usr/bin/env python3
"""Windows 版と Mac 版の結果（WindowsCompareY_*）を比べる。使い方: compare_files.py [例の数] [絞り込み]  a=自動判別 b=文字コード指定 s=保存したバイト"""
import glob, os, re, sys, collections
N = int(sys.argv[1]) if len(sys.argv) > 1 else 8; pat = sys.argv[2] if len(sys.argv) > 2 else ''
DATA = os.environ.get('DATA', 'data') + '/'   # make_files.py の出力 rand<番号>/ のあるフォルダー
def rd(f):
    b = open(f, 'rb').read(); s = b.decode('utf-16') if b[:2] in (b'\xff\xfe', b'\xfe\xff') else b.decode('utf-8-sig', 'replace'); d = {}; dl = []
    for l in s.replace('\r\n', '\n').split('\n'):
        if l.startswith('dialog='): dl.append(l[7:])
        elif l.startswith('file='): pass
        elif '=' in l and re.match(r'f\d+\.[ab]', l): k, v = l.split('=', 1); d[k] = v
    return d, dl
c = collections.Counter(); shown = 0; per = collections.Counter()
for wf in sorted(glob.glob('win/*/macros/*/WindowsCompareY_*.txt')):
    n = os.path.basename(wf)[:-4]; wd = os.path.dirname(wf) + '/'; md = 'mac/macros/%s/' % n
    if not os.path.exists(md + n + '.txt'): c['Mac なし'] += 1; continue
    (w, wdl), (m, mdl) = rd(wf), rd(md + n + '.txt')
    c['対話框 同じ' if wdl == mdl else '対話框 違う'] += 1
    for k in w:
        name = k.split('(')[0]; kind = name[-1]; c[kind + ' 全部'] += 1; src = open(DATA + 'rand' + n[-3:] + '/' + name, 'rb').read()
        same = w[k] == m.get(k)
        a = open(wd + name, 'rb').read() if os.path.exists(wd + name) else None; b = open(md + name, 'rb').read() if os.path.exists(md + name) else None
        sv = a == b; c[kind + (' 同じ' if same else ' 違う')] += 1; c[kind + ' 保存' + ('同じ' if sv else '違う')] += 1
        if same and sv: continue
        W = w[k].split(' ', 4); M = (m.get(k) or 'なし').split(' ', 4)
        why = '文字コード' if W[0] != M[0] else '改行' if W[1] != M[1] else '中身' if not same else '保存だけ'; per[(kind, why, W[0], M[0])] += 1
        t = '■ %s %s %s 元 %d バイト %s\n  W %s\n  M %s' % (n, k, why, len(src), src[:90].hex(' '), w[k][:330], (m.get(k) or 'なし')[:330])
        if not sv: t += '\n  保存 W %s %s\n       M %s %s' % (a is not None and len(a), a is not None and a[:80].hex(' '), b is not None and len(b), b is not None and b[:80].hex(' '))
        if pat and pat not in t: continue
        if shown < N: shown += 1; print(t)
for k in sorted(c): print(k, c[k])
for k, v in per.most_common(30): print('  ', k, v)
