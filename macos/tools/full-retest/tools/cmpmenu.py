import sys, re, os, collections
REF = os.path.abspath(os.path.join(os.path.dirname(__file__), '../..'))
# Mac 版改名后的菜单项 → 原版的名字（PR 163：功能名 F_EXITALL）
RENAMED = {'Sakura Note の全終了': 'サクラエディタの全終了'}
def norm(t):
    t = t.split('\\t')[0]
    t = re.sub(r'\(&.\)', '', t).replace('&', '')
    t = re.sub(r'\s*\((?:[A-Z0-9@\\.,]|\\\\)\)$', '', t)
    t = t.replace('...', '').replace('…', '').strip()
    return RENAMED.get(t, t)
def parse(path, section=None):
    out = {}; cur = None; stack = []
    for line in open(path, encoding='utf-8'):
        line = line.rstrip('\n')
        if line.startswith('== '):
            cur = line[3:].strip(); stack = []; continue
        if section and cur != section: continue
        if not line.strip() or line.strip() == '----': continue
        ind = (len(line) - len(line.lstrip(' '))) // 2
        s = line.strip()
        sub = s.endswith(' >')
        if sub: s = s[:-2]
        gray = '[grayed]' in s; chk = '[checked]' in s
        code = re.search(r'#(\d+)', s)
        title = norm(re.sub(r'\s*(\[grayed\]|\[checked\]|#\d+)', '', s))
        stack = stack[:ind] + [title]
        out[' > '.join(stack)] = (not gray, chk, code.group(1) if code else '', sub)
    return out
win = {
 'untitled': parse(f'{REF}/compare64/windows-reference/menu-main.txt', 'untitled'),
 'plain': parse(f'{REF}/compare64/windows-reference/menu-main.txt', 'sample.cpp'),
}
for st, f in [('sel', 'selection'), ('box', 'boxselect'), ('modified', 'modified'), ('view', 'viewmode'), ('untitledText', 'untitled-modified')]:
    p = f'{REF}/compare69/windows-reference/menus/{f}.txt'
    if os.path.exists(p): win[st] = parse(p)
mac = collections.defaultdict(dict)
for line in open(sys.argv[1], encoding='utf-8'):
    c = line.rstrip('\n').split('\t')
    if len(c) < 3: continue
    st, path, en = c[0], c[1], c[2] == '1'
    mac[st][' > '.join(norm(x) for x in path.split(' > '))] = (en, c[3] if len(c) > 3 else '')
# leaf-title index for Windows (menu structure differs on Mac)
rows = []
for st, items in mac.items():
    w = win.get(st, {})
    byleaf = collections.defaultdict(list)
    for p, v in w.items(): byleaf[p.split(' > ')[-1]].append((p, v))
    for p, (en, sub) in items.items():
        leaf = p.split(' > ')[-1]
        cand = w.get(p) and [(p, w[p])] or byleaf.get(leaf, [])
        if not cand: rows.append((st, p, en, '', 'Mac のみ')); continue
        wen = cand[0][1][0]
        rows.append((st, p, en, wen, 'OK' if en == wen else 'DIFF', cand[0][1][2]))
for r in rows: print('\t'.join(str(x) for x in r))
