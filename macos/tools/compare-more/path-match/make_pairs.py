#!/usr/bin/env python3
"""ファイル名とワイルドカードの組を作る（PathMatchSpec を Windows と Mac 版で比べる）。使い方: make_pairs.py <出力ファイル>   1 行 = 名前<TAB>条件"""
import sys
names = ['a', 'ab', 'abc', 'Makefile', 'makefile', 'README', 'a.txt', 'A.TXT', 'ab.txt', 'abc.txt', 'abc.TXT', 'a.b.txt', 'a.b', 'a.b.c.d', '.txt', '.gitignore', '..a', 'a.', 'a..txt', 'txt', 'a.txt2', 'a.tx', 'a.t', 'xa.txt',
         'a b.txt', ' a.txt', 'a .txt', 'a;b.txt', 'a.c', 'a.cpp', 'a.h', 'a.html', 'a.htm', '~a', '$a', 'x-y', 'x_y.z', '(a).txt', '[a].txt', '日本語', '日本語.txt', '日本.テキスト', 'ＡＢＣ.txt', 'ａｂｃ.txt', 'é.txt', 'É.txt', 'я.txt', 'Я.TXT', 'ω.txt', 'Ω.txt',
         'ß.txt', 'ﾊﾟ.txt', 'パ.txt', 'か゛.txt', '𠮷.txt', '𠮷', '😀.txt', 'İ.txt', 'i.txt', 'I.TXT', 'k.txt', 'K.txt', 'ǆ.txt', 'Ǆ.txt', 'ﬁ.txt', 'ø.txt', 'Ø.txt', 'ÿ.txt', 'Ÿ.txt']
specs = ['*', '*.*', '*.', '.', '', '**', '***', '?', '??', '???', '????', '?.*', '??.*', '???.*', '*?.*', '?*.*', '?*', '*?', '*??', '?*?', '*?*', 'a', 'a.*', 'ab.*', 'abc.*', 'abc.txt', 'abc*', 'abc*.*', 'a*', 'a*.*', 'a*b', 'a*b.*', '*b.*', '*a*', '*a*.*',
         'Makefile', 'Makefile.*', 'Makefile*', 'Makefile*.*', 'make*.*', 'README.*', '*.txt', '*.TXT', '*.t*', '*.t?t', '*.tx', '*.tx?', '*.tx*', '*.txt*', '*.txt?', '*.*txt', '*.*.*', '*.*.txt', '*.b.*', '*..*', '.*', '.*.*', '.txt', '..*', '*.c', '*.h', '*.c*', '*.htm', '*.htm?', '*.htm*',
         '*.txt;*.c', '*.c;*.txt', ' *.txt', '*.txt ', '*.c; *.txt', '*.c ;*.txt', ';*.txt', '*.txt;', '*.c;;*.txt', '*.c,*.txt', '*.c *.txt', 'a b.*', 'a b*', 'a;b.txt', '~*', '~?.*', '~a.*', '$*', '(*', '[a]*', '日本語', '日本語.*', '日*', '*語', '*語.*', '日??', '日??.*', '*日*', '*.テキスト', '*.テ*',
         'ａｂｃ.txt', 'ＡＢＣ.txt', 'ａ*', 'Ａ*', 'ＡＢＣ.*', 'é*', 'É*', 'é.txt', 'я*', 'Я*', 'я.txt', 'ω*', 'Ω*', 'ß*', 'SS*', 'ﾊ*', 'ハ*', 'パ*', 'か*', 'が*', '𠮷*', '𠮷', '?.txt', '??.txt', '😀*', 'i*', 'I*', 'İ*', 'k*', 'K*', 'ǆ*', 'Ǆ*', 'ﬁ*', 'fi*', 'ø*', 'Ø*', 'ÿ*', 'Ÿ*']
with open(sys.argv[1], 'w', encoding='utf-8', newline='\n') as f:
    for n in names:
        for s in specs: f.write(n + '\t' + s + '\n')
print(len(names) * len(specs))
