#!/usr/bin/env python3
"""でたらめな文書の色分けの対照マクロ（WindowsCompareC_<番号>.js）を作る。
使い方: make_color.py <出力フォルダー> <始めの種> <数> [タイプごとの文書の数=12]
17 のタイプそれぞれの書き方の部品（コメント・文字列・数値・キーワード・URL・ヒアドキュメント・全角・TAB など）を、種から決まる
でたらめな順番に並べた文書を作り、「色付き HTML コピー」（CopyColorHtml）の結果を書く。種ごとにタイプ別設定も変える
（頭の「// SAKURA-INI: 節<TAB>キー<TAB>値」。compare73/apply_ini73.py が sakura.ini に入れる）。"""
import glob, os, random, re, sys
out, first, n = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]); per = int(sys.argv[4]) if len(sys.argv) > 4 else 12
ROOT = os.environ.get('SAKURA_ROOT') or os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..')
def words(*files):
    r = []
    for f in files:
        s = open(os.path.join(ROOT, 'sakura_core/types', f), encoding='utf-8-sig').read()
        for b in re.findall(r'\*\s*g_\w+\s*\[\]\s*=\s*\{(.*?)\};', s, re.S):
            r += [w.replace('\\\\', '\\').replace('\\"', '"') for w in re.findall(r'(?:LTEXT\(|L|u)"((?:[^"\\]|\\.)*)"', b)]
    return r or ['key']
COMMON = ['http://example.com/a?b=c#d', 'https://www.a.co.jp/~x/', 'ftp://f.x/y', 'www.example.com', 'mailto:a@b.c', 'foo@bar.com', 'file://c:/x', '\\\\server\\share\\a.txt', 'C:\\dir\\a.txt', 'http://', 'HTTP://A.B/',
          'https://例.jp/あ', '(http://a.b/c)', '"http://a.b/c"', '<http://a.b>', "'http://a.b'", 'news:a', 'telnet://x', 'gopher://a', '　', '　　', '\t', '\t\t', ' ', '  ', '   ',
          '123', '0x1F', '0xzz', '1.5e+3', '0x', '1.2.3', '.5', '5.', '123abc', 'a1', '1L', '0b101', '1e', '1E-5f', '1,234', '-1', '1..2', '0x1.8p3', '12uLL', '1_000', '0xFFFFUL', '1e+', '１２３', '&H1F', '1#', '#1',
          '"', "'", '`', '\\', '\\"', "\\'", '""', "''", '\\\\', '"a"', "'a'", '"a\\"b"', "'a''b'", '"a""b"', '"あ"', '/*', '*/', '//', '#', '--', ';', '%', '{', '}', '(*', '*)', '<!--', '-->', 'REM ', 'rem x', 'Rem', '*', '#if 0', '#endif', '#if 1',
          '日本語', '「かぎ」', '＂', 'ｱｲｳ', '😀', 'が', 'あ', '漢字かな', 'é', '_', '$x', '@a', '&lt;', '&amp;', '<', '>', '&', '(', ')', '[', ']', '=', '+', ',', '.', ':', '::', '!', '?', '|', '~', '^', 'abc', 'x', 'foo_bar', 'aBc', 'If', 'END']
T = [
    ['a', 'メモ'], ['※', '・', '(1)', '『本』', '【a】', "'a b'", '"c d"', 'C:\\a b\\c.txt', '"C:\\a b\\c.txt"', '第1章', '-----'],
    ['#include <stdio.h>', '#include "a.h"', '#define A(x) \\', "L'a'", "'\\''", 'L"b"', 'u8"c"', 'R"(raw)"', 'R"x(raw " )x"', 'R"(', ')"', '/* a */', '// b \\', '/**/', '/*/', '*//*', '#if 0 // x', '@"c:\\"', "'ab'", "1'000", '#endif //', '0x1F;', 'a//b', '"a//b"', '"/*"'],
    ['<a href="x">', '</a>', '<br/>', "<p class='y'>", '<!-- a -->', '<!DOCTYPE html>', '<img src=a.png>', '<script>', '</script>', '<?php ?>', '&nbsp;', '<a', '">', '<!--a', 'a-->', 'width=100%', '<!---->', '<b>"</b>'],
    ["'a''b'", "'it", '/* a */', '-- b', 'q\'[a]\'', ':1', '%TYPE', '||', "'--'", '--/*', '/*--', '1.0', ':=', 'a.b'],
    ['000100 ', '000200* c', '      * d', '       MAIN SECTION.', '       01 A PIC X(10).', '*', '      *', '123456*', '1234567*', 'PIC 9(5)V99.', '.', "'a'"],
    ['/** a */', '/* a */', '// b', "'\\u0041'", '@Override', '"\\n"', '"""', 'a//b', "'\"'", '0x1FL', '1.0f', '/*/', '*/*/'],
    ['; c', 'mov ax, 1Fh', 'db "a"', "db 'a'", 'label:', '.data', '0FFh', "'a;b'", 'a;b', '%macro', '1010b'],
    ['# c', '/re/', '"a # b"', '$1', 'BEGIN {', '"a\\"', 'a#b', '/"/', "'#'"],
    ['REM c', 'rem', '@rem x', ':label', '%PATH%', '%%i', '::c', 'REMARK', 'remx', 'a rem b', '@echo off', '>nul', '"a rem b"', '&rem', '.rem'],
    ['{ a }', '(* b *)', '// c', "'a''b'", "#13#10", '{$I x}', ':=', '(*', '*)', '{', '}', "'{'", '(*)', '//{', '{//', '$1F', '1..2'],
    ['% c', '\\% d', '\\begin{a}', '\\end{a}', '$x^2$', '$$', '\\\\', '\\section{%', '\\verb|%|', '%%', '{\\bf x}', '\\alpha', '\\$', '\\\\%'],
    ['# c', "'a # b'", '"a # b"', 'q{a}', 'qw/a b/', '=pod', '=cut', '<<EOF;', 'EOF', '<<"EOT";', 'EOT', "<<'X';", 'X', '$#a', '$a{b}', 's/#//', '@{$x}', '__END__', '%h', '`ls`', '<<EOF . <<X;', 'print <<EOF', ' EOF', '$x # y', '$#'],
    ['# c', '"""', "'''", 'r"\\"', "r'\\'", 'b"x"', 'f"{a}"', 'u"x"', '"""a', 'a"""', "'''a'''", '"a" "b"', '#"""', '"#"', "'\"\"\"'", '\\', '"a\\', "'a\\", 'Rb"x"', '@d', '""""', '""""""', "''''", 'ur"a"', 'rb"', '"""\\"""'],
    ["' c", 'Rem d', '"a \' b"', '"a""b"', '&HFF', '&H', '_', '#1/1/2000#', "'", "a'b", 'x _', '#If', 'Dim', "\"'\"", '1!', '2#', '3%', '&O17', '&hff&'],
    ['{\\rtf1', '\\par', "\\'82", '}', '\\b0', '{\\*', '\\u1234?', '\\\\', '\\{'],
    ['[sec]', 'key=value', '; c', '// d', '# e', 'a=1', 'a="b;c"', '//', 'http://a//b', 'a=;b', '[a', 'k="v"', '[a]b', 'a//b'],
]
KW = [[], [], words('CType_Cpp.cpp'), words('CType_Html.cpp'), words('CType_Sql.cpp'), words('CType_Cobol.cpp'), words('CType_Java.cpp'), [], words('CType_Awk.cpp'), words('CType_Dos.cpp'), words('CType_Pascal.cpp'),
      words('CType_Tex.cpp'), words('CType_Perl.cpp'), words('CType_Python.cpp'), words('CType_Vb.cpp'), words('CType_Rich.cpp'), []]
NINTS = {}
raw = open(os.path.join(ROOT, 'macos/tools/compare69/windows-default.ini'), 'rb').read(); ini = raw.decode('utf-16' if raw[:2] in (b'\xff\xfe', b'\xfe\xff') else 'utf-8-sig').replace('\r\n', '\n')
COLORS = {}
for m in re.finditer(r'\[Types\((\d+)\)\](.*?)(?=\n\[|\Z)', ini, re.S):
    NINTS[int(m[1])] = re.search(r'^nInts=(.*)$', m[2], re.M)[1]; COLORS[int(m[1])] = dict(re.findall(r'^C\[(\w+)\]=(.*)$', m[2], re.M))
REGEX = ['/\\d+[a-z]+/k', '/[A-Z][a-z]+/k', '/"[^"]*"/k', '/[ぁ-ん]+/k', '/^\\s+/k', '/\\b\\w{3}\\b/k', '/[(){}]/k', '/(?<=a)b/k', '/\\/\\/.*/k', '/\\s+$/k', '/#\\w+/i', '/[\\x{3000}]+/k']
def settings(r, seed):
    s = {}
    if seed % 4 == 1: return s	# 既定の設定
    for t in range(17):
        if r.random() < 0.35: continue
        sec = 'Types(%d)' % t
        for c in r.sample(['HDC', 'NUM', 'URL', 'CTL', 'SQT', 'WQT', 'CMT', 'SPC', 'TAB', 'ZEN', 'KW1', 'KW2', 'NOT', 'EOL'], r.randint(0, 4)):
            if c in COLORS[t]: v = COLORS[t][c].split(','); v[0] = '0' if v[0] == '1' else '1'; s[sec, 'C[%s]' % c] = ','.join(v)
        for i, c in enumerate(['CMT', 'KW1', 'KW2', 'KW3', 'NUM', 'WQT', 'SQT', 'URL', 'HDC']):	# 見分けられるように全部ちがう色・太字・下線にする
            if (sec, 'C[%s]' % c) not in s and c in COLORS[t] and r.random() < 0.5: v = COLORS[t][c].split(','); v[1] = str(r.randint(0, 1)); v[2] = '%06x' % (0x101010 * (i + 1) + t); v[4] = str(r.randint(0, 1)); s[sec, 'C[%s]' % c] = ','.join(v)
        if r.random() < 0.5: v = NINTS[t].split(','); v[6] = str(r.randint(0, 4)); s[sec, 'nInts'] = ','.join(v)
        if r.random() < 0.4: s[sec, 'bStringLineOnly'] = str(r.randint(0, 1))
        if r.random() < 0.3: s[sec, 'bStringEndLine'] = str(r.randint(0, 1))
        if r.random() < 0.3: k = r.randint(1, 3); s[sec, 'szLineComment' + ('' if k == 1 else str(k))] = r.choice(['//', '#', ';', "'", '--', '%', 'REM', '*', '!']); s[sec, 'nLineCommentColumn' + ('' if k == 1 else str(k))] = str(r.choice([-1, -1, 0, 6, 1, -3, -8]))
        if r.random() < 0.3: a, b = r.choice([('/*', '*/'), ('{', '}'), ('(*', '*)'), ('<!--', '-->'), ('"""', '"""'), ('#if 0', '#endif'), ("'''", "'''"), ('=pod', '=cut')]); s[sec, 'szBlockCommentFrom2'] = a; s[sec, 'szBlockCommentTo2'] = b
        if r.random() < 0.3: s[sec, 'nKeywordSelect%d' % r.randint(3, 6)] = str(r.randint(0, 14))
        if r.random() < 0.35:
            s[sec, 'bUseRegexKeyword'] = '1'
            for i, x in enumerate(r.sample(REGEX, r.randint(1, 3))): s[sec, 'RxKey[%03d]' % i] = r.choice(['RK1', 'RK2', 'URL', 'CMT', 'KW1', 'WQT', 'TXT']) + ',' + x
            for c in ('RK1', 'RK2'): v = COLORS[t][c].split(','); v[0] = '1'; v[2] = '00%02x%02x' % (0xA0 + t, 0x40 + int(c[2])); s[sec, 'C[%s]' % c] = ','.join(v)
    return s
def document(r, t):
    lines = []
    for _ in range(r.randint(3, 14)):
        l = ''
        for _ in range(r.choice([0, 1, 2, 3, 4, 5, 7, 10])):
            k = r.random(); p = KW[t] if KW[t] and k < 0.25 else T[t] if k < 0.65 else COMMON
            l += r.choice(p) + (' ' if r.random() < 0.45 else '')
        lines.append(l)
    return '\r\n'.join(lines) + ('\r\n' if r.random() < 0.5 else '')
def js(s):
    o = ''
    for u in range(0, len(b := s.encode('utf-16-le', 'surrogatepass')), 2):
        c = b[u] | b[u + 1] << 8; o += {34: '\\"', 92: '\\\\', 13: '\\r', 10: '\\n', 9: '\\t'}.get(c) or (chr(c) if 32 <= c < 127 and c != 37 else '\\u%04X' % c)
    return '"' + o + '"'
template = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'color.js'), encoding='utf-8').read(); os.makedirs(out, exist_ok=True)
for seed in range(first, first + n):
    r = random.Random(seed * 7919); s = settings(r, seed); docs = [(t, document(r, t)) for t in range(17) for _ in range(per)]
    head = ''.join('// SAKURA-INI: %s\t%s\t%s\n' % (a, b, v) for (a, b), v in sorted(s.items()))
    with open(os.path.join(out, 'WindowsCompareC_%03d.js' % seed), 'w', encoding='utf-8', newline='\n') as f: f.write(head + template.replace('//DOCS//', ',\n'.join('\t[%d, %s]' % (t, js(d)) for t, d in docs)))
print('%d 本 × %d 文書 → %s' % (n, 17 * per, out))
