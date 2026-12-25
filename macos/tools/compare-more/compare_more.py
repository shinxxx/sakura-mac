#!/usr/bin/env python3
"""Windows 版と Mac 版の結果（WindowsCompareX_*.txt）を行ごとに比べる。使い方: compare_more.py <w|x|o|d> [例の数] [絞り込み（文字列）] [番号]
w 折り返し・x 検索と置換・o アウトライン・d 対話框。今のフォルダーに macros/（make_more.py が作ったもの）・win/<成果物の名前>/macros/<マクロ>/・mac/macros/<マクロ>/ を置いておく"""
import glob, json, os, re, sys, collections
kind = sys.argv[1]; N = int(sys.argv[2]) if len(sys.argv) > 2 else 8; pat = sys.argv[3] if len(sys.argv) > 3 else ''; only = sys.argv[4] if len(sys.argv) > 4 else ''
def rd(f):
    b = open(f, 'rb').read(); s = b.decode('utf-16') if b[:2] in (b'\xff\xfe', b'\xfe\xff') else b.decode('utf-8-sig', 'replace')
    d = {}; dl = []
    for l in s.replace('\r\n', '\n').split('\n'):
        if l.startswith('dialog='): dl.append(l)
        elif '=' in l: k, v = l.split('=', 1); d[k] = v
    return d, dl
def src(n):
    s = open('macros/%s.js' % n, encoding='utf-8').read(); o = {}
    for name in ('WRAP', 'SEARCH', 'OUTLINE'): o[name] = json.loads('[' + s.split('var %s = [' % name)[1].split('\n];')[0] + ']')
    st = {}
    for m in re.finditer(r'// SAKURA-INI: Types\((\d+)\)\t(\S+)\t(.*)', s): st.setdefault(int(m[1]), {})[m[2]] = m[3]
    return o, st
sh = lambda s: s.replace('\r\n', '↵').replace('\r', '←').replace('\n', '↓').replace('\t', '→').replace('　', '□')
tot = same = shown = crash = 0; per = collections.Counter()
for wf in sorted(glob.glob('win/*/macros/*/WindowsCompareX_*.txt')):
    n = os.path.basename(wf)[:-4]
    if only and only not in n: continue
    (w, wd), (m, md) = rd(wf), rd('mac/macros/%s/%s.txt' % (n, n))
    if kind == 'd':
        tot += 1; same += wd == md
        if wd != md and shown < N: shown += 1; print('■', n, len(wd), len(md)); print('  W', collections.Counter(wd).most_common(6)); print('  M', collections.Counter(md).most_common(6))
        continue
    data, st = src(n)
    for k in w:
        if k[0] != kind: continue
        if w[k] == 'CRASH': crash += 1; continue
        tot += 1
        if w[k] == m.get(k): same += 1; continue
        i = int(re.match(r'\w(\d+)', k)[1]); per[k.split('.')[1] if kind != 'x' else data['SEARCH'][i][2]] += 1
        if kind == 'w': t, c, d = data['WRAP'][i]; text = '%s 桁 %d 設定 %s\n  文書 %s' % (k, c, st.get(t - 1), sh(d))
        elif kind == 'x': d, key, o, rep, q, u = data['SEARCH'][i]; text = '%s 検索「%s」 %d 置換「%s」 0x%X\n  文書 %s' % (k, sh(key), o, sh(rep), q, sh(d))
        else: t, d = data['OUTLINE'][i]; text = '%s タイプ %d\n%s' % (k, t, '\n'.join('   %2d %s' % (j + 1, sh(l)) for j, l in enumerate(d.split('\r\n'))))
        if pat and pat not in text + w[k] + str(m.get(k)): continue
        if shown < N: shown += 1; print('■', n, text); print('  W', w[k]); print('  M', m.get(k))
print('%s：全部 %d、同じ %d、違う %d' % (kind, tot, same, tot - same), dict(per), '原版が落ちた', crash)
