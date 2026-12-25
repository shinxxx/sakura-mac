#!/usr/bin/env python3
"""「?」や「名前.*」のファイルの条件を Grep で比べるためのフォルダーと条件を作る。使い方: make_tree.py <出力フォルダー>（cases.txt は macos/tools/compare105/cases.txt と同じ書き方）"""
import os, sys
out = sys.argv[1]
files = ['a.htm', 'a.html', 'a.xls', 'a.xlsx', 'a.txt', 'ab.txt', 'abc', 'abc.txt', 'Makefile', 'Makefile.txt', 'x', 'xy', 'a.b.txt', 'ＡＢＣ.txt', 'é.txt', 'Я.txt', '日本語', '日本語.txt', '.dot', '.dot.txt', 'sub/s.htm', 'sub/s.html', 'sub1/t.htm', 'sub12/u.htm', 'su/v.htm', 'Ｄir/w.htm']
for f in files:
    p = os.path.join(out, 'tree', *f.split('/')); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'wb') as o: o.write(b'needle\r\n')
specs = ['*.htm?', '*.xls?', '*.html?', '*.ht??', '*.txt?', 'Makefile.*', 'Makefile?', 'abc.*', 'abc?', 'a?.txt', '?', '??', '???', '?.*', '??.*', '*.*.*', '.*', '.*.*', 'ａｂｃ*', 'É*', 'я*', '日本語.*', '日本語?', '*.htm*',
         '*.*;!*.htm?', '*.*;!Makefile.*', '*.*;!abc.*', '*.*;!ａｂｃ*', '*.htm*;#sub?', '*.htm*;#su?', '*.htm*;#sub*', '*.htm*;#ｄir', '*.htm*;#s??', '*.htm*;#sub.*', '*.htm*;#SUB']
with open(os.path.join(out, 'cases.txt'), 'w', encoding='utf-8', newline='\n') as o:
    for i, s in enumerate(specs): o.write('p%02d\tneedle\t%s\tSK\t\n' % (i, s))
print(len(files), len(specs))
