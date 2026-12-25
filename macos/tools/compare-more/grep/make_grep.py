#!/usr/bin/env python3
"""第 8 次の全面重測：でたらめなフォルダーと条件の Grep・Grep置換を Windows 版と比べるためのデータを作る。
使い方: make_grep.py <出力フォルダー> <種> <条件の数>
出力: cases.txt（macos/tools/compare105/cases.txt と同じ書き方）、tree/、sha.txt（両方の機械で同じものができたかの確認用）
乱数は自前（Python の版で変わらないように）。Windows 版は macos/tools/grep/windows-grep.ps1、Mac 版は GrepWindowsComparison（SAKURA_GREP_DATA）で動かす。"""
import hashlib, os, sys

out, seed, count = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])


class Rnd:
    def __init__(self, s): self.s = (s * 7919 + 12345) & 0xFFFFFFFF
    def n(self, k):
        self.s = (self.s * 1664525 + 1013904223) & 0xFFFFFFFF
        return (self.s >> 8) % k
    def pick(self, a): return a[self.n(len(a))]
    def p(self, percent): return self.n(100) < percent


r = Rnd(seed)
WORDS = ['abc', 'ABC', 'Abc', 'abcabc', 'foo_bar', 'foo', 'bar', 'a', 'x1', '123', '12.5', '日本語', '日本', '漢字', 'かな', 'カナ', 'ｶﾅ', 'ＡＢＣ', 'ａｂｃ', 'テスト', 'é', 'É', '//', '/*', '*/', '"abc"', "'x'", '(a)', '[b]', '{', '}', '=', '+', '-', '.', ',', ';', ':', '\\', '$', '^', '|', '#', '&', '<b>', '～', '−', '①', '髙', '　']
RARE = ['𠮷', '😀', '\x0b', '\x0c', '\x1a', '\x85', '\u2028', '\u3099', 'ß', 'Ω', 'ω', 'я', 'Я', '한', '\u200b']
SEPS = [' ', ' ', ' ', '\t', '', '', '  ', '　', ',']


def line(rare):
    s = ''
    for _ in range(r.n(9)):
        s += (r.pick(RARE) if rare and r.p(12) else r.pick(WORDS)) + r.pick(SEPS)
    return s


ENC = ['utf-8', 'utf-8', 'utf-8', 'utf-8-sig', 'cp932', 'cp932', 'cp932', 'euc_jp', 'iso2022_jp', 'utf-16-le-bom', 'utf-16-be-bom', 'latin-1', 'ascii', 'broken', 'binary']


def content():
    enc = r.pick(ENC)
    eols = r.pick([['\r\n'], ['\r\n'], ['\r\n'], ['\n'], ['\n'], ['\r'], ['\r\n', '\n', '\r']])
    rows = r.pick([0, 1, 1, 2, 3, 5, 8, 20, 60])
    if enc == 'binary':
        return bytes(r.pick([0, 1, 7, 10, 13, 32, 65, 97, 98, 99, 128, 200, 255]) for _ in range(r.n(200))) + b'abc'
    text = ''
    for i in range(rows):
        t = line(enc in ('utf-8', 'utf-8-sig', 'utf-16-le-bom', 'utf-16-be-bom'))
        if r.p(2): t += 'z' * (900 + r.n(1500)) + ' abc ' + 'y' * r.n(400)
        text += t + (r.pick(eols) if i < rows - 1 or r.p(75) else '')
    if enc == 'utf-16-le-bom': return b'\xff\xfe' + text.encode('utf-16-le', 'surrogatepass')
    if enc == 'utf-16-be-bom': return b'\xfe\xff' + text.encode('utf-16-be', 'surrogatepass')
    if enc == 'broken':
        b = bytearray(text.encode('utf-8'))
        for _ in range(1 + r.n(4)):
            if b: b[r.n(len(b))] = r.pick([0x80, 0xFF, 0xC3, 0xE3, 0x81, 0x40, 0x5C])
        return bytes(b)
    # 使えない文字は「?」にする（iso2022_jp はエスケープの戻しを含めて Python のまま）
    return text.encode(enc, 'replace')


STEM = ['a', 'b', 'abc', 'test', 'Test', 'data', 'zz', '1', '10', '2', 'x_y', 'x-y', 'x y', '日本語', '漢字', 'かな', 'カナ', 'ＡＢ', 'a.b', '(a)', '[a]', "a'b", 'a&b', '!a', '#a', '$a', '~a', '=a', '@a', 'é', 'Ab', 'aB']
EXT = ['.txt', '.txt', '.txt', '.TXT', '.c', '.h', '.cpp', '.bak', '.html', '', '.t', '.txt2', '.テキスト', '.log']
FOLDERS = ['sub', 'Sub2', 'deep', 'src', '日本', 'a b', 'x.d', '1']
root = os.path.join(out, 'tree')
os.makedirs(root, exist_ok=True)
folders = ['']
for _ in range(3 + r.n(6)):
    f = os.path.join(r.pick(folders), r.pick(FOLDERS))
    if f.lower() not in [x.lower() for x in folders] and f.count(os.sep) < 4: folders.append(f)
files, seen = [], set()
for _ in range(18 + r.n(20)):
    f = os.path.join(r.pick(folders), r.pick(STEM) + r.pick(['', '', str(r.n(20))]) + r.pick(EXT))
    if f.lower() in seen or f.lower() in [x.lower() for x in folders]: continue
    seen.add(f.lower()); files.append(f)
for f in folders: os.makedirs(os.path.join(root, f), exist_ok=True)
h = hashlib.sha1()
for f in files:
    b = content()
    with open(os.path.join(root, f), 'wb') as o: o.write(b)
    h.update(f.replace(os.sep, '/').encode('utf-8') + b'\0' + b + b'\0')

PLAIN = ['abc', 'ABC', 'a', 'foo', 'foo_bar', '日本', '日本語', 'カナ', 'ｶﾅ', 'ＡＢＣ', 'x1', '123', '12.5', '//', '/*', '(a)', '\\', '$', ' ', '\t', '　', 'é', 'bar ', ' abc', 'テスト', 'zzz', 'nothing', '①', '～', '髙', '<b>', "'x'", 'abc abc', '𠮷', 'Я']
REGEX = ['^abc', 'abc$', '[A-Z]+', '[a-z]{3}', '\\d+', '\\w+', '\\s+', '^$', '^\\s*$', '.', '.*', '.+', 'a|b', '(abc)+', '(a)(b)', '日.語', '[ぁ-ん]+', '[ァ-ヶ]+', '[一-龠]+', '\\babc\\b', 'abc(?=abc)', '(?<!abc)abc', '(foo|bar)_?', '^(.)\\1', 'x?', '[^a-z ]+', '\\t', '(?i)foo', '\\.', '\\\\', '\\$', '\\r', '\\n', '\\r\\n', 'c\\r?\\n', '^.{1,5}', '.{3}$', '[', '(', '*', '(?<n>a)\\k<n>', '\\x{3042}', '\\x41', '\\p{Lu}', '\\p{Han}+', '\\h', '\\R', '\\K', 'a\\Kb', '^', '$']
FILES = ['*.*', '*.*', '*.*', '*', '*.txt', '*.txt', '*.txt;*.c', '*.c *.h', '*.txt,*.cpp', '*.TXT', 'a*', '*a*', '?.txt', '??.*', '*.t?t', '*.', '*.*;!*.bak', '*.*;!*.txt;!*.c', '*.*;#sub', '*.*;#s*', '*.*;#sub;!a*', '*.txt;#deep;#日本', '日*', '*日本*', 'x*', '"x y*"', '*.html;*.log', 'abc.txt', '1*', '*.*;!1*', '*.txt*', '[a]*', '(a)*', '!*.txt', '#sub', '*b*;*c*', '*.cpp', '~*', '$*', '*.*;!日本語*;#1']
REPL = ['Z', '', 'あ', 'xyz', '$&', '[$&]', '$1', '<$1|$2>', '\\r\\n', '\\t', '$$', '\\\\', 'abc', '😀', '髙']
cases, used = [], set()
while len(cases) < count:
    regex = r.p(45); key = r.pick(REGEX if regex else PLAIN)
    opt = ('R' if regex else '') + ('S' if r.p(80) else '') + ('L' if r.p(35) else '') + ('W' if r.p(25) else '') + r.pick(['', '', 'P', 'P', 'N']) + r.pick(['', '1', '2', '3']) + ('F' if r.p(12) else '') + ('B' if r.p(18) else '') + ('D' if r.p(18) else '') + ('H' if r.p(15) else '')
    code = ''
    if r.p(75): opt += 'K'
    elif r.p(60): code = r.pick(['0', '1', '2', '3', '4', '5', '6', '7', '8', '99'])
    row = [key, r.pick(FILES), opt, code]
    if r.p(22): row[2] = row[2].replace('N', '') + ('O' if r.p(35) else ''); row.append(r.pick(REPL))
    k = '\t'.join(row)
    if '\t' in key or k in used: continue
    used.add(k); cases.append(row)
with open(os.path.join(out, 'cases.txt'), 'w', encoding='utf-8', newline='\n') as o:
    for i, c in enumerate(cases): o.write('s%dc%03d\t' % (seed, i) + '\t'.join(c) + '\n')
h.update(open(os.path.join(out, 'cases.txt'), 'rb').read())
with open(os.path.join(out, 'sha.txt'), 'w') as o: o.write('%d %d %s\n' % (len(files), len(cases), h.hexdigest()))
print(open(os.path.join(out, 'sha.txt')).read().strip())
