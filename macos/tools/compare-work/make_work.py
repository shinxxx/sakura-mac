#!/usr/bin/env python3
"""打鍵（V）・タグジャンプ（J）・バックアップ（U）の対照マクロを作る。
使い方: make_work.py <出力フォルダー> [V の本数=24] [J の本数=12] [U の本数=60]
        make_work.py list <マクロの出力フォルダー>…   バックアップの結果（ファイルの名前と中身）を files.txt に書く
頭の「// SAKURA-INI: 節<TAB>キー<TAB>値」は compare73/apply_ini73.py が sakura.ini に入れる。値の %SEP% は区切り（Windows「\\」、Mac「/」）。"""
import os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def listing(folder):
    rows = []; own = os.path.basename(os.path.normpath(folder)); parent = os.path.join(folder, os.pardir)
    # 詳細設定の「..%SEP%up-$1-$0.*」は 1 つ上のフォルダーにできる（$1 = このフォルダーの名前）
    above = [(parent, None, [n for n in os.listdir(parent) if n.startswith('up-') and own in n and os.path.isfile(os.path.join(parent, n))])]
    for d, _, names in list(os.walk(folder)) + above:
        for n in names:
            rel = os.path.relpath(os.path.join(d, n), folder).replace(os.sep, '/')
            if rel in ('files.txt', 'done.txt', 'dialogs.txt', 'results.log', 'progress.log') or rel.startswith(os.path.basename(folder.rstrip('/\\')) + '.') or rel.startswith('result-dummy'):
                continue
            data = open(os.path.join(d, n), 'rb').read()
            if data.startswith(b'\xef\xbb\xbf'): data = data[3:]
            rows.append('%s\t%s' % (rel, data.decode('utf-8', 'replace').replace('\r', '\\r').replace('\n', '\\n')[:200]))
    with open(os.path.join(folder, 'files.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(sorted(rows)) + '\n')


def read(name): return open(os.path.join(HERE, name), encoding='utf-8').read()


def write(out, name, ini, text):
    head = ''.join('// SAKURA-INI: %s\t%s\t%s\n' % x for x in ini)
    open(os.path.join(out, name + '.js'), 'w', encoding='utf-8', newline='\n').write(head + text)


def typing(out, count):
    # ChangeType の番号（1 始まり）。スマートインデントは C/C++（3）と Java（7）だけ既定で有効
    for seed in range(1, count + 1):
        r = random.Random('V%d' % seed)
        types = r.choice([[3], [3], [3], [3, 7], [2, 3], [1, 2, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 17]])
        ini = []
        if seed % 4 != 1:
            pool = [('bAutoIndent', '0'), ('bAutoIndent_ZENSPACE', '0'), ('bRTrimPrevLine', '1'), ('nIndentLayout', '1'), ('nIndentLayout', '2'), ('bInsSpace', '1'), ('szIndentChars', '*#>'),
                    ('szIndentChars', '日 -'), ('nSmartIndent', '0'), ('nSmartIndent', '1'), ('nSmartIndent', '1'), ('bIndentCppStringIgnore', '1'), ('bIndentCppStringIgnore', '0'), ('bIndentCppCommentIgnore', '1'),
                    ('bIndentCppCommentIgnore', '0'), ('bIndentCppUndoSep', '1'), ('bIndentCppUndoSep', '0')]
            chosen = dict(r.sample(pool, r.randint(1, 6)))
            for t in types: ini += [('Types(%d)' % (t - 1), k, v) for k, v in sorted(chosen.items())]
            common = [('bIsFreeCursorMode', '1'), ('bOverWriteFixMode', '1'), ('bNotOverWriteCRLF', '0'), ('bEnableLineModePaste', '0'), ('bAutoColmnPaste', '0')]
            ini += [('Common', k, v) for k, v in r.sample(common, r.choice([0, 0, 1, 2]))]
        text = read('typing.js')
        for k, v in (('SEED', seed), ('COUNT', 130), ('STEPS', 14), ('TYPES', str(types))): text = text.replace('%' + k + '%', str(v))
        write(out, 'WindowsCompareV_%03d' % seed, ini, text)


def jump(out, count):
    names = ['self.txt', 'self.cpp', 'self file.txt', '自分.txt', 'self(2).txt', 'self-1.2.c', 'Makefile', 'a,b.txt', 'S E.x', 'x=y.log', "it's.txt", '[a].h']
    for seed in range(1, count + 1):
        text = read('jump.js')
        for k, v in (('SEED', seed), ('COUNT', 220), ('SELF', names[(seed - 1) % len(names)]), ('SORTED', seed % 2), ('TAGCODE', [0, 4][seed // 2 % 2])): text = text.replace('%' + k + '%', str(v))
        write(out, 'WindowsCompareJ_%03d' % seed, [], text)


def backup(out, count):
    formats = ['$0_%Y%m%d.*', '$0.bak', 'bk%SEP%$0.*', '$1-$0.*.bak', '$0.%H.*', '%Y%SEP%$0.*', '$0$x.*', '$0_%%.*', '$0?.*', '$$0.*', '$0_%y%m%d_%H%M%S.*.bak', '$0.*.*', '$0$0.*b', '%SEP%x$0.*', '..%SEP%up-$1-$0.*', 'n1%SEP%n2%SEP%$0.*',
               '$0_%Y年%m月%d日.*', '$9$0.b', '$0.*~', '%A$0.*', '$0 %M .*']
    for seed in range(1, count + 1):
        r = random.Random('U%d' % seed)
        kind = [1, 5, 3, 6, 2, 4][seed % 6]
        flags = r.choice([56, 63, 62, 32, 8, 7, 48, 0, 24, r.randint(1, 63)])
        gen = r.choice([1, 2, 3, 5, 10, 0])
        ini = [('bBackUp', 1), ('bBackUpDialog', 0), ('nBackUpType', kind), ('bBackUpType2_Opt1', flags), ('bBackUpType2_Opt2', ord(r.choice('bb~0B')) << 16 | gen)]
        if r.random() < 0.35: ini += [('bBackUpFolder', 1), ('szBackUpFolder', r.choice(['%OUT%%SEP%bk', '%OUT%%SEP%bk%SEP%', '%OUT%%SEP%n1%SEP%n2', '%OUT%%SEP%sub dir', '%OUT%%SEP%日本', '%OUT%']))]
        advanced = r.random() < 0.4
        if advanced: ini += [('bBackUpPathAdvanced', 1), ('szBackUpPathAdvanced', r.choice(formats)), ('bBackUpType2_Opt4', r.choice([0, 2, 4]))]
        saves = 1 if (kind in (2, 4) or advanced) and r.random() < 0.7 else r.choice([1, 2, 4, 7, 12])
        ch = chr(ini[4][1] >> 16)
        pre = {1: ['a.bak'], 5: ['a.txt.bak'], 3: ['a.%s00' % ch, 'a.%s01' % ch, 'a.%s03' % ch], 6: ['a.txt.%s00' % ch, 'a.txt.%s02' % ch]}.get(kind, []) if r.random() < 0.6 else []
        text = read('backup.js')
        for k, v in (('SEED', seed), ('SAVES', saves), ('PRE', '[%s]' % ', '.join('"%s"' % p for p in pre))): text = text.replace('%' + k + '%', str(v))
        write(out, 'WindowsCompareU_%03d' % seed, [('Common', k, v) for k, v in ini], text)


if sys.argv[1] == 'list':
    for f in sys.argv[2:]: listing(f)
else:
    out = sys.argv[1]
    n = [int(x) for x in sys.argv[2:5]] + [24, 12, 60][len(sys.argv[2:5]):]
    os.makedirs(out, exist_ok=True)
    typing(out, n[0]); jump(out, n[1]); backup(out, n[2])
    print(n, out)
