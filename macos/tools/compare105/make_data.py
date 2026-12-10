#!/usr/bin/env python3
"""第 105 步：Grep・Grep置換の対照に使うフォルダーを作る（Windows・Mac の CI で同じものを作る）。
使い方: make_data.py [作るフォルダー]（省略すると この フォルダーの tree/。tree/ はリポジトリに入れてある）
"""
import os, sys


def w(root, rel, data):
    p = os.path.join(root, *rel.split('/'))
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'wb') as f:
        f.write(data)


def main(root):
    os.makedirs(root, exist_ok=True)
    crlf = '\r\n'
    w(root, 'a.txt', crlf.join(['abc ABC abcdef xabc', '日本語のテキスト abc', '\ttab\tabc', '', 'Abc_abc abc-abc abc.abc', 'end abc abc abc']).encode('utf-8') + b'\r\n')
    w(root, 'b.c', crlf.join(['int abc = 1; // コメント abc', 'char *s = "ABC";', 'Abc_def', 'x = abc+abc;']).encode('cp932') + b'\r\n')
    w(root, 'c.txt', b'\xff\xfe' + crlf.join(['abc 漢字', 'xyz', 'ABC']).encode('utf-16-le') + '\r\n'.encode('utf-16-le'))
    w(root, 'd.txt', b'\xfe\xff' + crlf.join(['abc 漢字 BE', 'xyz']).encode('utf-16-be') + '\r\n'.encode('utf-16-be'))
    w(root, 'e.txt', crlf.join(['日本語 abc EUC', 'かな ABC']).encode('euc_jp') + b'\r\n')
    w(root, 'f.txt', crlf.join(['日本語 abc JIS', 'ｶﾅ abc']).encode('iso2022_jp_ext') + b'\r\n')
    w(root, 'g.txt', b'\xef\xbb\xbf' + crlf.join(['ＡＢＣ abc 𠮷 abc', 'é ü abc', '𠮷野家']).encode('utf-8') + b'\r\n')
    w(root, 'h.bak', b'abc backup\r\n')
    w(root, 'i.TXT', b'ABC upper ext abc\r\n')
    w(root, 'eol.txt', b'abc crlf\r\nabc lf\nabc cr\rabc end')
    lines = []
    for i in range(1, 201):
        lines.append(('line %d abc' % i) if i % 10 == 0 else ('line %d' % i))
    w(root, 'many.txt', crlf.join(lines).encode('ascii') + b'\r\n')
    w(root, 'long.txt', (('x' * 3000) + ' abc ' + ('y' * 100) + '\r\nshort abc\r\n').encode('ascii'))
    w(root, 'bin.dat', b'\x00\x01abc\x00\xff\xfe binary abc\r\n\x00')
    w(root, 'empty.txt', b'')
    w(root, 'noeol.txt', b'last abc')
    w(root, 'sub/s1.txt', b'abc in sub\r\nABC in sub\r\n')
    w(root, 'sub/deep/s2.c', b'/* ABC deep */\r\nint abc;\r\n')
    w(root, 'sub2/s3.txt', b'abc sub2\r\n')
    w(root, '日本語名.txt', 'abc 日本語ファイル名\r\n'.encode('utf-8'))
    w(root, 'space name.txt', b'abc space\r\n')
    w(root, 'zz.txt', b'abcabcabc\r\naabbcc\r\n')
    w(root, 'l1.txt', 'café abc É\r\n'.encode('latin-1'))


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), 'tree'))
