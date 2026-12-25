#!/usr/bin/env python3
"""でたらめな入力の対照マクロ（WindowsCompareX_<番号>.js）を作る：折り返し（w）・検索と置換（x）・アウトライン解析の印（o）。
使い方: make_more.py <出力フォルダー> <始めの種> <数> [倍率=1]
種ごとにタイプ別設定（禁則・英文ワードラップ・ぶら下げ・折り返し行インデント・TAB 幅・TSV モード）も変える（頭の「// SAKURA-INI:」）。"""
import os, random, re, sys, unicodedata
out, first, n = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]); scale = float(sys.argv[4]) if len(sys.argv) > 4 else 1
ROOT = os.environ.get('SAKURA_ROOT') or os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..')
raw = open(os.path.join(ROOT, 'macos/tools/compare69/windows-default.ini'), 'rb').read(); ini = raw.decode('utf-16' if raw[:2] in (b'\xff\xfe', b'\xfe\xff') else 'utf-8-sig').replace('\r\n', '\n')
NINTS = {int(m[1]): re.search(r'^nInts=(.*)$', m[2], re.M)[1] for m in re.finditer(r'\[Types\((\d+)\)\](.*?)(?=\n\[|\Z)', ini, re.S)}
def js(s):
    o = ''; b = s.encode('utf-16-le', 'surrogatepass')
    for u in range(0, len(b), 2):
        c = b[u] | b[u + 1] << 8; o += {34: '\\"', 92: '\\\\', 13: '\\r', 10: '\\n', 9: '\\t'}.get(c) or (chr(c) if 32 <= c < 127 and c != 37 else '\\u%04X' % c)
    return '"' + o + '"'
# ---- 折り返し
JA = 'あいうえおかきくけこさしすせそ漢字仮名交文章編集機能行末禁則処理折返表示長'
HEAD = '、。，．・？！゛゜ヽヾゝゞ々ー）］｝」』!),.:;?]}｡｣､･ｰﾞﾟぁぃぅぇぉっゃゅょァィゥェォッャュョ％'
TAIL = '（［｛「『([{｢￥＄$\\'
def wraptext(r):
    lines = []
    for _ in range(r.randint(1, 5)):
        l = ''
        if r.random() < 0.3: l += r.choice(['\t', '  ', '　', '    ', '\t\t', ' 　'])
        for _ in range(r.randint(0, 22)):
            k = r.random()
            if k < 0.30: l += ''.join(r.choice(JA) for _ in range(r.randint(1, 6)))
            elif k < 0.55: l += ''.join(r.choice('abcdefgXYZ019_') for _ in range(r.randint(1, 9)))
            elif k < 0.70: l += ''.join(r.choice(HEAD) for _ in range(r.choice([1, 1, 1, 2, 3])))
            elif k < 0.78: l += ''.join(r.choice(TAIL) for _ in range(r.choice([1, 1, 2])))
            elif k < 0.88: l += r.choice([' ', '  ', '　', '\t'])
            elif k < 0.94: l += ''.join(r.choice('ｱｲｳｴｵｶｷｸﾊﾞﾊﾟ') for _ in range(r.randint(1, 5)))
            else: l += r.choice(["-", "'", '"', '/', '--', "don't", 'http://a.b/c', '1,234.5', '…', '―', '～', 'é', '○', '①', 'x-y', 'a.b'])
        lines.append(l)
    return '\r\n'.join(lines) + ('\r\n' if r.random() < 0.4 else '')
def width(s): return sum(2 if unicodedata.east_asian_width(c) in 'WFA' else 1 for c in s)
def tsvtext(r, mode):
    """TSV・CSV モードの文書と、一番広い列の幅（折り返し桁数が列より狭いと原版は止まらなくなるので、広い桁数を選ぶ）"""
    d = '\t' if mode == 1 else ','; lines = []; widest = 0
    for _ in range(r.randint(1, 6)):
        f = [''.join(r.choice(JA + 'abcdefg0123  ' + ('\t' if mode == 2 and r.random() < 0.1 else '')) for _ in range(r.choice([0, 1, 1, 2, 3, 5, 8]))) for _ in range(r.randint(1, 7))]
        widest = max([widest] + [width(x) for x in f]); lines.append(d.join(f))
    return '\r\n'.join(lines) + ('\r\n' if r.random() < 0.4 else ''), widest
def wrapdoc(r, t, s):
    mode = int(s[('Types(%d)' % t, 'nInts')].split(',')[11])
    if mode == 0: return t + 1, r.choice([10, 11, 12, 13, 16, 20, 24, 30, 40, 60]), wraptext(r)
    d, w = tsvtext(r, mode); return t + 1, max(w + 8, r.choice([20, 24, 30, 40, 60, 80])), d
def wrapsettings(r, t):
    v = NINTS[t].split(','); v[3] = str(r.choice([4, 4, 8, 2, 3])); v[9] = str(r.randint(0, 1)); v[11] = str(r.choice([0, 0, 0, 1, 2])); s = {'nInts': ','.join(v)}
    for k in ('bKinsokuHead', 'bKinsokuTail', 'bKinsokuRet', 'bKinsokuKuto', 'bKinsokuHide'):
        if r.random() < 0.5: s[k] = str(r.randint(0, 1))
    if r.random() < 0.7: s['szKinsokuHead'] = ''.join(r.sample([c for c in HEAD if c not in ',"'], r.randint(3, 25)))
    if r.random() < 0.7: s['szKinsokuTail'] = ''.join(r.sample([c for c in TAIL if c not in ',"\\'], r.randint(2, 8)))
    if r.random() < 0.5: s['szKinsokuKuto'] = ''.join(r.sample([c for c in '、。，．､｡.!?' if c != ','], r.randint(1, 6)))
    if r.random() < 0.5: s['nIndentLayout'] = str(r.randint(0, 2))
    return s
# ---- 検索と置換
DOCW = ['abc', 'ABC', 'aBc', 'aab', 'abab', 'xyz', 'xx', '123', 'a1b2', '0', 'あいう', 'あ', 'いあい', 'アイウ', 'ｱｲｳ', 'ＡＢＣ', 'ａ', '漢字', '日本語', ' ', '  ', '　', '\t', '_', '.', ',', '-', '"', '(', ')', 'é', 'É', 'ß', 'ſ', 'K', 'Σς', '𠮷', 'foo_bar', 'a b', '$', '\\', '/', '*', 'aaa', 'bbb', 'cab', 'Straße', 'ﬁ', 'i', 'I', 'İ']
ATOM = ['a', 'b', 'c', 'x', 'A', 'あ', 'い', 'ア', 'ｱ', 'Ａ', '漢', '1', ' ', '　', '\\t', '\\s', '\\S', '\\w', '\\W', '\\d', '\\D', '.', '[abc]', '[^abc]', '[a-z]', '[A-Z]', '[ぁ-ん]', '[ァ-ヶ]', '[0-9]', '[^あ]', '\\x41', '\\.', '\\\\', '\\(', '-', '_', 'ab', 'bc', 'あい', 'é', 'ß', '𠮷', 'k', 's', 'i']
ONIG = ['[[:alpha:]]', '[[:digit:]]', '[[:space:]]', '[[:upper:]]', '[[:lower:]]', '[[:punct:]]', '[[:word:]]', '\\x{3042}', '\\h', '\\H', '\\p{Hiragana}', '\\p{Katakana}', '\\p{Han}', '\\P{Han}', '\\p{Alpha}', '\\p{Upper}', '[\\w&&[^a-c]]', '\\R', '\\X', '\\A', '\\z', '\\Z', '\\x{20BB7}', '\\n', '\\r', '\\r\\n', '(?i:ab)', '(?-i:AB)', '(?x: a b )', '(?>a+)', 'a++', 'a?+', '\\K', '(?#c)', '[^\\r\\n]', '\\Qa.b\\E', '\\v', '\\f', '\\N']
NOQ = ('\\A', '\\z', '\\Z', '\\K', 'a++', 'a?+', '(?#c)')
META = '\\.^$|()[]{}*+?'
def lit(s): return ''.join('\\' + c if c in META else '\\t' if c == '\t' else c for c in s)
class Gen:
    def __init__(self, r, words): self.r, self.words, self.groups = r, words, 0
    def atom(self):
        r = self.r; k = r.random()
        if k < 0.45: w = r.choice(self.words); i = r.randrange(len(w)); return lit(w[i:i + r.choice([1, 1, 2, 3])])
        if k < 0.80: return r.choice(ATOM)
        return r.choice(ONIG)
    def seq(self, depth):
        r = self.r; s = ''
        for _ in range(r.choice([1, 1, 2, 2, 3]) if depth == 0 else r.choice([1, 1, 2])):
            k = r.random()
            if k < 0.08 and depth == 0: s += r.choice(['^', '$', '\\b', '\\B']); continue
            if k < 0.26 and depth < 2:
                q = r.choice(['(%s)', '(%s)', '(?:%s)', '(?:%s|%s)', '(%s|%s)', '(?=%s)', '(?!%s)', '(?<=a)%s', '(?<!あ)%s'])
                if q[1] != '?': self.groups += 1
                a = q % tuple(self.seq(depth + 1) for _ in range(q.count('%s'))); single = q[:3] not in ('(?=', '(?!', '(?<')
                if single and re.search(r'[*+?}]\)?$', a.rstrip(')') ): single = False
            else: a = self.atom(); single = a not in NOQ
            if single and r.random() < 0.35:
                if len(a) > 1 and not re.fullmatch(r'\\.|\[.*\]|\(.*\)|\\[pPx]\{\w+\}', a): a = '(?:' + a + ')'
                a += r.choice(['*', '+', '?', '*?', '+?', '??', '{2}', '{1,3}', '{0,2}', '{2,}'])
            s += a
        if depth == 0 and self.groups and r.random() < 0.25: s += '\\1'
        return s
def fits(r, c):
    """1 文字 c に合う書き方"""
    o = [lit(c), lit(c), lit(c), '.', '[' + ('\\' + c if c in '\\]^-[' else '\\t' if c == '\t' else c) + 'x]', '(' + lit(c) + ')', '(?:' + lit(c) + '|zz)', lit(c) + '?', lit(c) + '+', lit(c) + '*', lit(c) + '{1,2}', lit(c) + '+?', '(' + lit(c) + ')?', '(?:' + lit(c) + ')*', '\\S?', '.*', '.+?', '.*?']
    if c.isalnum() or c == '_': o += ['\\w', '\\w+', '\\w*?', '[^ \\t]', '\\S', '\\S+', '(\\w)', '[\\w&&[^!]]', '\\b' + lit(c) if r.random() < 0.3 else '\\w']
    if c.isdigit(): o += ['\\d', '\\d+', '[0-9]', '[[:digit:]]']
    if 'a' <= c <= 'z': o += ['[a-z]', '[a-z]+', '[[:lower:]]', '[A-Z]', c.upper(), '(?i:' + c.upper() + ')', '[[:alpha:]]']
    if 'A' <= c <= 'Z': o += ['[A-Z]', '[[:upper:]]', '[a-z]', c.lower(), '\\p{Upper}']
    if 'ぁ' <= c <= 'ん': o += ['[ぁ-ん]', '\\p{Hiragana}', '\\p{Hiragana}+', '\\x{%04X}' % ord(c), '[^\\x00-\\x7F]' if r.random() < 0.02 else '[^a]']
    if 'ァ' <= c <= 'ヶ': o += ['[ァ-ヶ]', '\\p{Katakana}']
    if '一' <= c <= '龥': o += ['\\p{Han}', '[一-龥]', '\\p{Han}+?']
    if c in ' \t　': o += ['\\s', '\\s+', '[[:space:]]', '\\s*', '\\h' if r.random() < 0.3 else '\\s', '\\W']
    if ord(c) > 0xFFFF: o = [c, c + '+', '.', '\\x{%X}' % ord(c), '[' + c + ']', '(' + c + ')', '\\S', '\\X', '[^a]']
    return r.choice(o)
def fitting(r, doc):
    line = r.choice([l for l in re.split(r'\r\n|\r|\n', doc) if l] or ['a']); i = r.randrange(len(line)); p = line[i:i + r.choice([1, 2, 2, 3, 4, 6])]
    s = ''.join(fits(r, c) for c in p); g = len(re.findall(r'(?<!\\)\((?!\?)', s))
    if i == 0 and r.random() < 0.3: s = '^' + s
    if i + len(p) == len(line) and r.random() < 0.4: s += r.choice(['$', '$', '\\r\\n', '\\R', '\\s*$', '\\n', '(?=\\r)', '\\b'])
    if r.random() < 0.15: s = r.choice(['(?<=%s)' % lit(line[i - 1]) if i else '\\b', '(?<!q)', '(?!q)', '\\b', '\\B', '(?i)', '(?s)', '(?m)']) + s
    if r.random() < 0.12: s += r.choice(['|', '|\\s', '|^', '|$', '|あ', '(?!q)', '(?=.|$)', '\\K', '\\b'])
    if g and r.random() < 0.15: s += '\\%d?' % r.randint(1, min(g, 9))
    return s
BAD = ['(', '[a', '*a', 'a{2', '(?<=a+)b', '\\x41', '\\2', '(a', 'a)', '[b-a]', '(?~ab)', '\\141', '(?<n>a)\\k<n>', '(?<n>a)(b)\\1', '\\2(a)', '\\']
REP = ['', 'Z', '$&', '[$&]', '$1', '\\1', '$1$1', '\\r\\n', '\\t', '\\n', 'あ', '$0', '\\0', '$2', '\\\\', '$$', '\\$1', '<$1|$2>', '$`', "$'", '$+', '\\x{3042}', '\\U$&', '&', 'a', '𠮷', '$10', '\\a']
def searchcase(r):
    words = r.sample(DOCW, r.randint(3, 7))
    doc = '\r\n'.join(''.join(r.choice(words) for _ in range(r.choice([0, 1, 2, 4, 6, 9]))) for _ in range(r.randint(1, 6))) + ('\r\n' if r.random() < 0.4 else '')
    if r.random() < 0.1: doc = doc.replace('\r\n', r.choice(['\n', '\r']))
    k = r.random()
    times = 6
    if k < 0.12: key, opt = Gen(r, words).seq(0), 4
    elif k < 0.78: key, opt = fitting(r, doc), 4
    elif k < 0.79: key, opt, times = r.choice(BAD), 4, 1
    else: w = ''.join(r.choice(words) for _ in range(r.choice([1, 1, 2]))); i = r.randrange(len(w)); key, opt = w[i:i + r.choice([1, 1, 2, 3, 9])], 0
    opt |= r.choice([0, 0, 0, 2, 2, 1, 3]); rep = r.choice(REP) if opt & 4 else r.choice(['', 'Z', 'あ', 'ab', '$1', '\\n', 'aa'])
    return doc, key, opt, rep, r.choice([0, 0, 0, 0, 0x100, 0x200, 0x300]), times
# ---- アウトライン解析（タイプごとの部品）
F = {
 0: ['#include <a.h>', 'int f(int a)', '{', '}', '};', 'class A {', 'class B : public A', 'struct S', 'void A::g() const', 'namespace n {', 'namespace n::m {', 'if (x) {', 'for (;;)', '// c', '/* a', '*/', 'template<class T>', 'T h(T t) {', 'extern "C" {', '#define X(a) {', '#if 1', '#else', '#endif', '#elif 2', 'enum E { a, b };', 'enum class F : int {', 'typedef struct {', 'operator+(A b) {', '~A() {}', 'int x = f(1);', 'return;', 'static int z(', 'int a,', 'int b)', 'union U {', '"{"', "'{'", 'R"(}{)"', 'int y[] = { 1, 2 };', 'A::A() : x(1) {', 'auto k = [](int a) {', '  }', 'int main() try {', 'public:', 'interface I {', '__declspec(dllexport) int q() {', 'else {', 'void f2() noexcept {', 'do {', 'struct T2 { int a; };', 'class C;', 'L"}"', 'A::operator int() {', '#define Y \\', 'case 1: {'],
 1: ['CREATE OR REPLACE PACKAGE p IS', 'PACKAGE BODY p IS', 'PROCEDURE a IS', 'FUNCTION b RETURN NUMBER IS', 'BEGIN', 'END;', 'END a;', 'END LOOP;', '-- c', '/* x', '*/', 'IF a THEN', 'END IF;', 'PROCEDURE c;', 'FUNCTION d(x NUMBER)', 'RETURN 1;', "'PROCEDURE'", 'AS', 'procedure e as', 'LOOP', 'CASE', 'IS', ';', 'DECLARE', 'END p;', 'PACKAGE q', '('],
 2: ['第1章 あ', '1. a', '1) b', '(1) c', '■ d', '・ e', '※ f', '① g', '一、h', 'Ａ．i', '1.2.3 j', '  (2) k', 'x', '○ l', '【m】', '[n]', '☆ o', '10. p', '(a) q', 'ア r', '(あ) s', '▼t', '●', '　１．u', '◎v'],
 3: ['class A {', 'public class B extends A {', 'void f() {', '}', 'public static void main(String[] a) {', 'interface I {', '// c', '/* x', '*/', 'if (a) {', 'int x = 1;', 'B() {', 'package p;', 'import java.util.*;', '@Override', 'enum E { A, B }', 'new Runnable() {', '};', 'abstract void g();', 'private int h(int a, int b)', '{', 'throws E {', 'class C<T> {', '"{"', "'}'", 'static {', 'for (;;) {', 'return new A() {', 'record R(int a) {'],
 4: ['000100 IDENTIFICATION DIVISION.', '000200 PROGRAM-ID. a.', '000300 PROCEDURE DIVISION.', '000400 MAIN SECTION.', '000500 A-1.', '000600*A-2.', '000700     MOVE A TO B.', '       X SECTION.', '       Y.', '           Z.', 'abc.', '000800 END PROGRAM a.', '       ', '000900 日本.', '001000 A B C.', '001100 "x".'],
 5: ['main proc', 'main endp', 'a:', '.data', 'x db 1', 'seg1 segment', 'seg1 ends', '; c', 'mov a, b', 'm macro', 'endm', 's struct', 's ends', 'f PROC near', 'f ENDP', '  b:', 'proc', 'c proc ; d', 'extern', '_z:', '\tl2:\tnop'],
 6: ['sub a {', 'sub b', '{', '}', 'package P;', '# sub c {', '=pod', '=cut', 'sub d;', '  sub e {', 'sub f($) {', '__END__', 'my $x = sub {', 'package Q::R;', 'sub a::b {', 'sub\tg {', 'subx {', "sub h' {", 'sub i{', 'use strict;'],
 7: ['Sub A()', 'End Sub', 'Function B(x) As Integer', 'End Function', 'Property Get C()', 'End Property', "' c", 'Rem d', 'Private Sub D()', 'Public Declare Function E Lib "x" ()', 'Class F', 'End Class', 'Type G', 'End Type', 'Enum H', 'End Enum', 'Const I = 1', 'Dim x', 'Sub', 'Friend Sub J ()', 'Event K()', 'Static Sub L()', 'Module M', 'End Module', 'Namespace N', 'End Namespace', 'Structure O', 'End Structure', 'Global Const P = 1', 'Private Type Q', 'Public Enum R', 'Private Const S As Long = 1', 'Overrides Sub T()', 'Protected Function U()', '  sub v', 'Operator +(a)', 'Interface W', 'End Interface', 'If a Then Sub'],
 8: ['WZ', '.a', '..b', '...c', 'd', ' .e', '.', '..', '. f', '....g', '.h.i', '\t.j', '.あ'],
 9: ['<html>', '<head>', '<title>t</title>', '</head>', '<body>', '<h1>a</h1>', '<h2>b', '</h2>', '<div class="x">', '</div>', '<p>', '<br>', '<br/>', '<!-- <h1>c</h1> -->', '<ul><li>d</li>', '</ul>', '<table><tr><td>e</td></tr></table>', '</body>', '</html>', '<h3>f</h3><h4>g</h4>', '<script>', '</script>', 'text', '<a href="b">k</a>', '<H1>L</H1>', '<div\r\nid=1>', '<img src="a>b">', '<?xml version="1.0"?>', '<x:y z="1"/>', '<h1', '>', '<hr>', '<b><i>m</b></i>', '&lt;h1&gt;', '<h6>n</h6>', '<dl><dt>o<dd>p</dl>', '<input>', '<form name=q>'],
 10: ['\\section{a}', '\\subsection{b}', '\\chapter{c}', '\\part{d}', '\\begin{e}', '\\end{e}', '% \\section{f}', '\\section*{g}', '\\subsubsection{h}', '\\paragraph{i}', '\\appendix', 'x \\section{j} y', '\\label{k}', '\\section', '{l}', '\\section{a\\{b}', '\\include{m}', '\\sectionx{n}', '\\documentclass{o}', '\\verb|\\section{p}|', '\\begin{verbatim}', '\\end{verbatim}', '\\section [q]{r}', '\\section{', 's}', '\\input{t}'],
 11: ['# a', '#a', '# a:', '\t# b', '[c]', '  [d]', 'e=1', '[f', 'g]', ';[h]', '[]', '[i]x', '[ j ]', '#', '//[k]', '[[l]]', '［m］'],
 12: ['def a():', '\tdef b():', '    def c(x):', 'class D:', 'class E(D):', '# def f():', '"""', 'def g():', "'''", 'if x:', '    pass', 'def h(a,', '      b):', 'async def i():', '@d', 'lambda x: x', '\treturn 1', 'def j (x) -> int:', 'class  K :', 'def', 'def 日本():', '        def l(): pass', '"def m():"', 'x = "\\', 'def n():', 'elif y:', 'try:', '  class O: pass', '\\'],
 13: ['-module(a).', 'f(X) ->', '    X.', 'f(1) -> 1;', 'f(2) -> 2.', '% c', 'g() ->', '    ok.', '-define(A, 1).', 'h(X) when X > 1 ->', '-spec f(X) -> X.', "'i'() -> 1.", 'j(', ' X) -> X.', '-record(r, {a}).', 'fun(X) -> X end', '"->".', '-export([f/1]).'],
}
KIND = {0: [(0, r'')], 2: [], }
TYPE = [(1, 2), (2, 2), (3, 0), (4, 9), (5, 1), (6, 4), (7, 3), (8, 5), (9, 2), (10, 0), (11, 0), (12, 10), (13, 6), (14, 12), (15, 7), (16, 9), (17, 11)]	# ChangeType の番号、部品の種類
def outlinedoc(r, k):
    lines = []
    for _ in range(r.randint(2, 16)):
        x = r.choice(F[k]) if r.random() < 0.93 else r.choice(F[r.choice(list(F))])
        if r.random() < 0.15: x = r.choice(['\t', '  ', ' ', '　']) + x
        if r.random() < 0.10: x += r.choice([' ', '\t', ' // x', ' {', ' }', ';', r.choice(F[k])])
        if r.random() < 0.04: x = x[:r.randint(0, len(x))]
        lines.append(x)
    return '\r\n'.join(lines) + ('\r\n' if r.random() < 0.6 else '')
here = os.path.dirname(os.path.abspath(__file__)); template = open(os.path.join(here, 'more.js'), encoding='utf-8').read(); os.makedirs(out, exist_ok=True)
for seed in range(first, first + n):
    r = random.Random(seed * 104729); s = {}
    for t in range(6): s.update({('Types(%d)' % t, k): v for k, v in wrapsettings(r, t).items()})
    W = [wrapdoc(r, t, s) for t in range(6) for _ in range(int(20 * scale))]
    X = [searchcase(r) for _ in range(int(150 * scale))]; O = [(t, outlinedoc(r, k)) for t, k in TYPE for _ in range(int(3 * scale))]
    head = ''.join('// SAKURA-INI: %s\t%s\t%s\n' % (a, b, v) for (a, b), v in sorted(s.items()))
    body = template.replace('//WRAP//', ',\n'.join('\t[%d, %d, %s]' % (t, w, js(d)) for t, w, d in W)).replace('//SEARCH//', ',\n'.join('\t[%s, %s, %d, %s, %d, %d]' % (js(d), js(k), o, js(p), q, u) for d, k, o, p, q, u in X)).replace('//OUTLINE//', ',\n'.join('\t[%d, %s]' % (t, js(d)) for t, d in O))
    with open(os.path.join(out, 'WindowsCompareX_%03d.js' % seed), 'w', encoding='utf-8', newline='\n') as f: f.write(head + body)
print('%d 本（1 本に 折り返し %d・検索 %d・アウトライン %d）→ %s' % (n, len(W), len(X), len(O), out))
