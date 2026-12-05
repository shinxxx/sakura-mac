#!/usr/bin/env python3
"""第 64 步：メインメニュー（menu-main.txt）を Windows 版と Mac 版で比べる。
使い方: compare_menu.py <windows menu-main.txt> <mac menu-main.txt> [section]  → TSV（場所, windows, mac, 種類）"""
import re, sys, difflib

def parse(path, section):
    items, cur, stack = [], None, []
    for line in open(path, encoding='utf-8'):
        line = line.rstrip('\n')
        if line.startswith('== '):
            cur = line[3:]
            stack = []
            continue
        if cur != section or not line.strip():
            continue
        depth = (len(line) - len(line.lstrip(' '))) // 2
        body = line.strip()
        stack = stack[:depth]
        if body == '----':
            items.append(('/'.join(stack), '----', '', set(), None))
            continue
        sub = body.endswith(' >')
        if sub:
            body = body[:-2]
        m = re.search(r' #(\d+)$', body)
        fid = m.group(1) if m else None
        if m:
            body = body[:m.start()]
        flags = set(re.findall(r' \[(\w+)\]', body))
        body = re.sub(r' \[\w+\]', '', body)
        text, _, key = body.partition('\\t')
        plain = re.sub(r'\(&.\)', '', text).replace('&', '')
        items.append(('/'.join(stack), plain, key, flags, fid if not sub else 'sub'))
        if sub:
            stack.append(plain)
    return items

def label(it):
    return it[1] if it[1] == '----' else '%s%s' % (it[1], '' if it[4] in (None, 'sub') else ' #' + it[4])

def main():
    section = sys.argv[3] if len(sys.argv) > 3 else 'sample.cpp'
    w, m = parse(sys.argv[1], section), parse(sys.argv[2], section)
    print('place\twindows\tmac\tkind')
    # メニューごと（親の名前）に、項目の並びを比べる
    parents = []
    for it in w + m:
        if it[0] not in parents:
            parents.append(it[0])
    for p in parents:
        a = [it for it in w if it[0] == p]
        b = [it for it in m if it[0] == p]
        sa, sb = [label(x) for x in a], [label(x) for x in b]
        for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, sa, sb, autojunk=False).get_opcodes():
            if op == 'equal':
                for x, y in zip(a[i1:i2], b[j1:j2]):
                    if x[1] == '----':
                        continue
                    for f in ('grayed', 'checked', 'radio'):
                        if (f in x[3]) != (f in y[3]):
                            print('%s/%s\t%s\t%s\t%s' % (p, x[1], f if f in x[3] else '-', f if f in y[3] else '-', f))
                    if bool(x[2]) != bool(y[2]):
                        print('%s/%s\t%s\t%s\tkey' % (p, x[1], x[2] or '-', y[2] or '-'))
                continue
            print('%s\t%s\t%s\t%s' % (p or '(top)', ' | '.join(sa[i1:i2]) or '-', ' | '.join(sb[j1:j2]) or '-', op))


if __name__ == '__main__':
    main()
