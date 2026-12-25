#!/usr/bin/env python3
"""検索（x）の違いを、レイアウトの桁でなく論理の文字位置に直して比べる（𠮷 の幅は Windows 13/7 桁、Mac 2 桁）。使い方: compare_search.py [例の数] [絞り込み]（フォルダーの置き方は compare_more.py と同じ）"""
import glob, os, re, sys, collections, unicodedata
sys.argv = [sys.argv[0]] + sys.argv[1:]; N = int(sys.argv[1]) if len(sys.argv) > 1 else 10; pat = sys.argv[2] if len(sys.argv) > 2 else ''
src_ = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'compare_more.py'), encoding='utf-8').read(); g = {}; exec(src_[:src_.index('sh = lambda')].replace('kind = sys.argv[1]; ', 'kind = "x"; ').replace("len(sys.argv) > 2 else 8", "len(sys.argv) > 9 else 8"), g); rd, src = g['rd'], g['src']
sh = lambda s: s.replace('\r\n', '↵').replace('\r', '←').replace('\n', '↓').replace('\t', '→').replace('　', '□')
HALF = set('éÉßﬁſİK·')
def model(line, half, full, sur, tab):
    """桁の文字列 → 文字位置（1 始まり）"""
    x = 0; d = collections.defaultdict(list); i = 0
    def col(x): return '%d%s' % (x // half + 1, '+' if x % half else '')
    while i <= len(line):
        d[col(x)].append(i + 1)
        if i == len(line): break
        c = line[i]
        if c == '\t': x = (x // (tab * half) + 1) * tab * half
        elif ord(c) > 0xFFFF: x += sur
        elif c in HALF: x += half
        elif unicodedata.east_asian_width(c) in 'WFA' and c not in '\\': x += full
        else: x += half
        i += 1
    return d
def conv(s, doc, half, full, sur, tab):
    lines = re.split(r'\r\n|\r|\n', doc); ms = {}
    def p(m):
        y = int(m[1])
        if y > len(lines): return m[0]
        if y not in ms: ms[y] = model(lines[y - 1], half, full, sur, tab)
        q = ms[y].get(m[2])
        if not q:
            big = max(int(k.rstrip('+')) for k in ms[y])
            return '%d:#EOL' % y if int(m[2].rstrip('+')) >= big else m[0] + '?'
        return '%d:#%s' % (y, '/'.join(map(str, q)))
    a = s.split('| '); return '| '.join(re.sub(r'(\d+):(\d+\+?)', p, t) for t in a[:2]) + '| ' + (a[2] if len(a) > 2 else '')
def c_last(why,o): return ('正規' if o & 4 else '普通')+why
c = collections.Counter(); shown = 0
for wf in sorted(glob.glob('win/*/macros/*/WindowsCompareX_*.txt')):
    n = os.path.basename(wf)[:-4]; (w, _), (m, _) = rd(wf), rd('mac/macros/%s/%s.txt' % (n, n)); data, st = src(n); v = st.get(16, {}).get('nInts', '0,0,0,4,0,0,0,0,0,0,0,0').split(','); tsv, tab = v[-1], int(v[3])
    for i, (d, key, o, rep, q, u) in enumerate(data['SEARCH']):
        a, b = w['x%d' % i], m.get('x%d' % i, '')
        if a == b: c['そのまま同じ'] += 1; continue
        if tsv == '1' and '\t' in d or tsv == '2' and (',' in d): c['TSV・CSV モード（比べない）'] += 1; continue
        A, B = conv(a, d, 7, 14, 13, tab), conv(b, d, 7, 14, 14, tab)
        if A == B: c['文字の位置は同じ（𠮷 の幅だけ違う）'] += 1; continue
        PA, PB = A.split('| '), B.split('| ')
        why = '上検索・単語単位' if o & 1 and PA[0] == PB[0] and PA[2] == PB[2] else 'İ' if 'İ' in d + key and o & 4 == 0 else '改行の中' if re.search(r'\\K|\\X|\\B|\\R', key) and o & 4 else ''
        c['違う %s %s' % ('正規' if o & 4 else '普通', why)] += 1
        t = '■ %s x%d 検索「%s」 %d 置換「%s」 0x%X %s\n  文書 %s\n  W %s\n  M %s' % (n, i, sh(key), o, sh(rep), q, why, sh(d), A, B)
        if pat and pat != c_last(why, o): continue
        if shown < N: shown += 1; print(t)
print(dict(c))
