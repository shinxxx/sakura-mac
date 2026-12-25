#!/usr/bin/env python3
"""「変換」の対照マクロ（WindowsCompareK_*.js）を作る。使い方: make_convert.py <出力> [Mac 版の結果のフォルダー（macros/ の親）] [種]
1 回目は結果なしで作って Mac 版で動かし、2 回目は Mac 版のハッシュを入れて作る（Windows 版は違うところだけ中身を書く）"""
import os, re, sys
here = os.path.dirname(os.path.abspath(__file__)); out = sys.argv[1]; mac = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] != '-' else None; seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
A, S = [['a', 16]], [['s', 3]]
enc = [('SJIStoJIS', 'JIStoSJIS'), ('SJIStoEUC', 'EUCtoSJIS'), ('SJIStoUTF8', 'UTF8toSJIS'), ('SJIStoUTF7', 'UTF7toSJIS')]
G = [
    [(c, A + S + [['t', 1]], '') for c in ('ToLower', 'ToUpper', 'ToHankaku', 'ToHankata')],
    [(c, A + S + [['t', 1]], '') for c in ('ToZenEi', 'ToHanEi', 'ToZenKata', 'ToZenHira', 'HanKataToZenKata', 'HanKataToZenHira')],
    [('LTrim', [['l', 16], ['t', 2]], ''), ('RTrim', [['r', 16], ['t', 2]], ''), ('TABToSPACE', [['t', 5], ['s', 2]], ''), ('SPACEToTAB', [['t', 5], ['s', 2]], ''), ('SortAsc', [['m', 3], ['s', 2]], ''), ('SortDesc', [['m', 3], ['s', 2]], ''), ('Merge', [['m', 3]], '')],
] + [[(a, A + S + [['b', 2]], b)] for a, b in enc] + [[(b, A + [['b', 3], ['s', 1]], '')] for a, b in enc] + [[(b, A + [['b', 3], ['s', 1]], '')] for b in ('CodeCnvUNICODEtoSJIS', 'CodeCnvUNICODEBEtoSJIS', 'AutoToSJIS')]
t = open(here + '/convert.js', encoding='utf-8').read(); os.makedirs(out, exist_ok=True)
def rd(f):
    b = open(f, 'rb').read(); s = b.decode('utf-16') if b[:2] in (b'\xff\xfe', b'\xfe\xff') else b.decode('utf-8-sig', 'replace'); return s.replace('\r\n', '\n').split('\n')
for i, g in enumerate(G):
    name = 'WindowsCompareK_%03d' % (i + 1); e = ''
    if mac:
        e = ''.join('\t"%s": %s,\n' % m.groups() for m in (re.match(r'([\w+.]+\.\d+)=(\d+)$', l) for l in rd('%s/macros/%s/%s.txt' % (mac, name, name))) if m) + '\t"__on": 1'
    c = ',\n'.join('\t["%s", [%s], "%s"]' % (n, ', '.join('["%s", %d]' % tuple(k) for k in ks), b) for n, ks, b in g)
    s = t.replace('//EXPECT//', e).replace('var SEED = 1; //SEED//', 'var SEED = %d;' % seed).replace('//CMDS//', c).replace('//SAVE//\n', '')
    open('%s/%s.js' % (out, name), 'w', encoding='utf-8', newline='\n').write(s)
print(len(G))
