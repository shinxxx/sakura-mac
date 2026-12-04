#!/usr/bin/env python3
"""第 64 步：対話框・共通設定・タイプ別設定のページを Windows 版（windows-dump.ps1）と Mac 版（Step64DumpTests）で控件ごとに比べる。
控件は ID（Windows は数値を sakura_rc.h で名前に）で対にし、ID のない文字（IDC_STATIC）は文字で対にする。
位置は Mac の対話框単位（dlu=）を原版のテンプレート（sakura_rc.rc・.rc2）の値と比べる（差が 4 単位以上のとき）。
使い方: compare_dialog.py <windows dialogs/> <mac dialogs/>  → TSV（対話框, ページ, 控件, 項目, windows, mac）"""
import os, re, sys, glob, collections
sys.path.insert(0, os.path.dirname(__file__))
import rcparse

RC = rcparse.dialogs()
IDS = rcparse.ids()

def norm(t):
    t = t.replace('\\r\\n', '\\n').replace('\\r', '\\n')
    t = re.sub(r'\(&(.)\)', r'(\1)', t)
    t = t.replace('&&', '\0').replace('&', '').replace('\0', '&')
    return t.strip()

def parse_kv(line):
    """ctrl 行を辞書に（text= と items= は最後まで）"""
    d = {}
    m = re.search(r' (items|text)=', line)
    head = line
    tail = ''
    if m:
        head, tail = line[:m.start()], line[m.start() + 1:]
    for tok in head.split()[1:]:
        k, _, v = tok.partition('=')
        d[k] = v
    # tail: 「items=a|b text=x」「text=x」
    m2 = re.match(r'items=(.*?) text=(.*)$', tail)
    if m2:
        d['items'], d['text'] = m2.group(1), m2.group(2)
    else:
        m3 = re.match(r'text=(.*?)(?: (count=\d+.*))?$', tail)
        if m3:
            t = m3.group(1)
            # Windows：ボタンは「text=… check=N」、スピンは「text=… pos=N」
            while True:
                mt = re.search(r' (check|pos|sel)=(-?\d+)$', t)
                if not mt:
                    break
                d[mt.group(1)] = mt.group(2)
                t = t[:mt.start()]
            d['text'] = t
            if m3.group(2):
                for tok in re.findall(r'(\w+)=(\S*)', m3.group(2).split(' items=')[0]):
                    d[tok[0]] = tok[1]
                if ' items=' in m3.group(2):
                    d['items'] = m3.group(2).split(' items=', 1)[1]
        elif tail.startswith('items='):
            d['items'] = tail[6:]
    return d

def load(path):
    """{ページ名: {'ctrls': [...], 'taborder': [...], 'size': ...}}（ページのない対話框は ''）"""
    pages = collections.OrderedDict()
    cur = ''
    pages[cur] = {'ctrls': [], 'taborder': [], 'size': '', 'rows': {}}
    last = None
    for line in open(path, encoding='utf-8-sig'):
        line = line.rstrip('\n')
        if line.startswith('page '):
            m = re.match(r'page (\d+) (.*)', line)
            cur = m.group(1) + ' ' + m.group(2)
            pages[cur] = {'ctrls': [], 'taborder': [], 'size': '', 'rows': {}}
        elif line.startswith('ctrl '):
            last = parse_kv(line)
            pages[cur]['ctrls'].append(last)
        elif line.startswith('taborder'):
            pages[cur]['taborder'] = line.split(' ', 1)[1].split(',') if ' ' in line else []
        elif line.startswith('size'):
            pages[cur]['size'] = line
        elif line.startswith('  ') and last is not None:
            last.setdefault('rows', []).append(line.strip())
        elif line.strip() == 'none':
            pages[cur]['none'] = True
    return pages

def win_key(c, mac_ids):
    i = int(c.get('id', '0'))
    if i in (-1, 65535, 0):
        return 'S:' + norm(c.get('text', ''))
    names = IDS.get(i, [])
    for n in names:
        if n in mac_ids:
            return n
    return names[0] if names else '#%d' % i

def mac_key(c):
    i = c.get('id', '-')
    if i in ('-', ''):
        return 'S:' + norm(c.get('text', ''))
    return i

def guess_rc(names):
    best, score = None, 0
    for k, d in RC.items():
        s = len(names & {c['id'] for c in d['controls']})
        if s > score:
            best, score = k, s
    return best

def compare_page(dlg, page, w, m, out):
    mac_ids = {c.get('id') for c in m['ctrls']}
    spins_m = [c for c in m['ctrls'] if c.get('kind') == 'stepper' and c.get('id') in ('-', '')]
    for c in w['ctrls']:
        if c.get('class') == 'msctls_updown32' and spins_m:
            sp = spins_m.pop(0)
            i = int(c.get('id', '0'))
            sp['id'] = (IDS.get(i) or ['#%d' % i])[0]
    W = collections.OrderedDict()
    for c in w['ctrls']:
        k = win_key(c, mac_ids)
        while k in W: k += "'"
        W[k] = c
    M = collections.OrderedDict()
    for c in m['ctrls']:
        k = mac_key(c)
        while k in M: k += "'"
        M[k] = c
    # ID で対にならなかったものは、アクセスキーを除いた文字で対にする（Mac の独自の ID・アクセスキーのない文字）
    def loose(t):
        return re.sub(r'\((?:&)?[A-Z0-9]\)', '', norm(t)).replace('...', '').replace('…', '').strip()
    unmatched_m = [k for k in M if k not in W]
    for k in list(W):
        if k in M:
            continue
        lt = loose(W[k].get('text', ''))
        if not lt:
            continue
        for mk in unmatched_m:
            if loose(M[mk].get('text', '')) == lt:
                M[k] = M.pop(mk)
                unmatched_m.remove(mk)
                break
    idd = guess_rc({k for k in W if not k.startswith('S:')})
    rcc = {c['id']: c for c in RC[idd]['controls']} if idd else {}
    def row(ctrl, field, a, b):
        out.append((dlg, page, idd or '', ctrl, field, a, b))
    for k, c in W.items():
        if k not in M:
            if c.get('visible') == '0':
                continue
            row(k, 'Mac にない', norm(c.get('text', '')) or c.get('class', ''), '-')
            continue
        d = M[k]
        if norm(c.get('text', '')) != norm(d.get('text', '')) and c.get('class') not in ('Edit', 'msctls_hotkey32', 'SysListView32', 'SysTreeView32', 'msctls_updown32', 'ComboBox'):
            same_loose = loose(c.get('text', '')) == loose(d.get('text', ''))
            row(k, 'アクセスキー' if same_loose else '文字', c.get('text', ''), d.get('text', ''))
        if c.get('visible') != d.get('visible'):
            row(k, '表示', c.get('visible'), d.get('visible'))
        if c.get('enabled') != d.get('enabled') and c.get('visible') == '1':
            row(k, '有効', c.get('enabled'), d.get('enabled'))
        if 'check' in c and 'check' in d and c['check'] != d['check']:
            row(k, 'チェック', c['check'], d['check'])
        if c.get('class') == 'Edit' and norm(c.get('text', '')) != norm(d.get('text', '')):
            row(k, '値', c.get('text', ''), d.get('text', ''))
        for f in ('sel', 'count', 'pos'):
            if f in c and f in d and c[f] != d[f]:
                row(k, f, c[f], d[f])
        if 'items' in c and 'items' in d and norm(c['items']) != norm(d['items']):
            row(k, '項目', c['items'], d['items'])
        if c.get('class') == 'ListBox' and 'items' in c and d.get('rows') is not None:
            a = [norm(x) for x in c['items'].split('|')] if c['items'] else []
            b = [norm(re.sub(r'^row \*?', '', x)) for x in d['rows']]
            if a != b:
                row(k, '行', ' / '.join(a[:30]), ' / '.join(b[:30]))
        elif c.get('rows') or d.get('rows'):
            a = [norm(x) for x in c.get('rows', [])]
            b = [norm(x) for x in d.get('rows', [])]
            if a != b:
                row(k, '行', ' / '.join(a[:30]), ' / '.join(b[:30]))
        # 位置（テンプレートの対話框単位）
        r = rcc.get(k)
        if r and 'dlu' in d and 'rect' in r and not k.startswith('IDC_SPIN'):	# スピンは原版が実行時に相手の Edit の右に付ける
            try:
                x, y, ww, hh = [float(v) for v in d['dlu'].split(',')]
                rx, ry, rw, rh = r['rect']
                # チェック・ラジオは Mac が文字に合わせて幅を縮める、コンボボックスの高さは原版はリストの高さ：大きさは比べない
                fit = r['kw'] in ('AUTOCHECKBOX', 'AUTORADIOBUTTON', 'CHECKBOX', 'RADIOBUTTON', 'COMBOBOX', 'LTEXT') or \
                    any(t in r.get('style', '') for t in ('BS_AUTOCHECKBOX', 'BS_AUTORADIOBUTTON', 'BS_3STATE', 'BS_AUTO3STATE', 'BS_CHECKBOX', 'CBS_'))
                if max(abs(x - rx), abs(y - ry)) >= 4 or (not fit and (abs(ww - rw) >= 8 or abs(hh - rh) >= 6)):
                    row(k, '位置', '%d,%d,%d,%d' % (rx, ry, rw, rh), '%.0f,%.0f,%.0f,%.0f' % (x, y, ww, hh))
            except ValueError:
                pass
    for k, d in M.items():
        if k not in W and d.get('visible') == '1':
            row(k, 'Mac だけ', '-', norm(d.get('text', '')) or d.get('kind', ''))
    # Tab 順（両方にある ID だけ）
    wt = [win_key({'id': t, 'text': ''}, mac_ids) for t in w['taborder'] if t.lstrip('-').isdigit()]
    mt = [t for t in m['taborder']]
    common = set(wt) & set(mt)
    a = [t for t in wt if t in common]
    b = []
    for t in mt:
        if t in common and t not in b:
            b.append(t)
    if a != b and a:
        row('(Tab 順)', 'Tab 順', ','.join(a), ','.join(b))

def main():
    wdir, mdir = sys.argv[1], sys.argv[2]
    out = []
    names = sorted(set(os.path.basename(p)[:-4] for p in glob.glob(os.path.join(wdir, '*.txt'))) |
                   set(os.path.basename(p)[:-4] for p in glob.glob(os.path.join(mdir, '*.txt'))))
    for n in names:
        wp, mp = os.path.join(wdir, n + '.txt'), os.path.join(mdir, n + '.txt')
        if not os.path.exists(wp) or not os.path.exists(mp):
            out.append((n, '', '', '', 'ダンプなし', 'あり' if os.path.exists(wp) else 'なし', 'あり' if os.path.exists(mp) else 'なし'))
            continue
        w, m = load(wp), load(mp)
        if w[''].get('none') or m[''].get('none'):
            out.append((n, '', '', '', '開かない', 'none' if w[''].get('none') else '開く', 'none' if m[''].get('none') else '開く'))
            continue
        wpages = [p for p in w if p]
        mpages = [p for p in m if p]
        if wpages:
            for i, p in enumerate(wpages):
                mp_ = [q for q in mpages if q.split(' ', 1)[0] == p.split(' ', 1)[0]]
                if not mp_:
                    out.append((n, p, '', '', 'ページ', 'あり', 'なし'))
                    continue
                if p.split(' ', 1)[1] != mp_[0].split(' ', 1)[1]:
                    out.append((n, p, '', '', 'ページ名', p, mp_[0]))
                compare_page(n, p, w[p], m[mp_[0]], out)
        else:
            compare_page(n, '', w[''], m[''], out)
    print('dialog\tpage\tidd\tcontrol\tfield\twindows\tmac')
    for r in out:
        print('\t'.join(str(x).replace('\t', ' ') for x in r))

main()
