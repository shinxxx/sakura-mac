#!/usr/bin/env python3
"""マウスの対照（compare-mouse）の操作の一覧 ops/<組>.tsv を作る。Windows 版（windows-mouse.ps1）と Mac 版が同じ一覧を読む。
使い方: make_ops.py <出力フォルダー>
1 行 1 操作（タブ区切り）：
  set <節> <キー> <値>            設定（ファイルの始めだけ）
  doc <番号> <タイプ> <折り返し> <TAB 幅> <文書>   文書を入れ直して、選択なし・先頭にする（\\r \\n \\t \\\\）
  at <行> <桁>                    キャレットを置く
  mouse <修飾 -/S/A/C/SC> <回数> <行,桁;行,桁…>   最初の点で <回数> 回押し、最後の 1 回は押したまま次の点へ動かして離す
                                  行は画面の行（1 始まり）、桁は半角の幅を 1 とした位置（0 始まり、小数）。負は行番号の所
  mac <式>                        マクロの 1 文"""
import os, random, sys, unicodedata
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
DOCS = {
    'A': (2, 120, 4, "abc def ghi_jkl foo.bar(baz);\r\n日本語のテキスト ＡＢＣ ｱｲｳ かな漢字カナ\r\n\tif (a == 10) {\r\n\r\n  x = y + 1;   \r\nword\r\n長い行の中の long words と 記号「かっこ」!?\r\n}\r\nlast line"),
    'B': (2, 120, 4, "one two  three\r\n\t\ttabbed\ttext\r\n漢字とひらがな、カタカナ。\r\n\r\na\r\n\r\nend of text\r\n"),
    'C': (2, 20, 4, "wrapped lines of ASCII words are folded here\r\n折り返しのある日本語の長い行です、ここで折れます\r\nshort\r\n\tindent and more words to fold\r\n\r\ntail"),
    'D': (2, 120, 4, ""),
    'E': (2, 120, 4, "single line without eol"),
    'F': (2, 120, 8, "a\r\n\r\n\r\n    b    \r\n\t\r\n\tc\t\td\r\nああ　いい　うう\r\n\r\n"),
}
def width(s, tab):
    x = 0
    for c in s:
        if c == '\t': x = (x // tab + 1) * tab
        else: x += 2 if unicodedata.east_asian_width(c) in 'FWA' else 1
    return x
def rows(doc):
    _, wrap, tab, text = DOCS[doc]; r = []
    for line in text.split('\r\n'):
        w = width(line, tab)
        while w > wrap: r.append(wrap); w -= wrap
        r.append(w)
    return r
def esc(s): return s.replace('\\', '\\\\').replace('\r', '\\r').replace('\n', '\\n').replace('\t', '\\t')
class Gen:
    def __init__(self, name, seed, sets=()):
        self.r = random.Random(seed); self.name = name; self.n = 0
        self.lines = ['set\t%s\t%s\t%s' % s for s in sets]
    def start(self, doc=None):
        self.doc = doc or self.r.choice('AAABBCCCDEFF'); t = DOCS[self.doc]; self.n += 1
        self.lines.append('doc\t%s%d\t%d\t%d\t%d\t%s' % (self.name, self.n, t[0], t[1], t[2], esc(t[3])))
        text = t[3].split('\r\n'); y = self.r.randrange(len(text)); x = self.r.randint(0, min(12, len(text[y])))
        self.lines.append('at\t%d\t%d' % (y + 1, x + 1))
    def point(self, number=0.1, below=0.08):
        r, R = self.r, rows(self.doc); k = r.random(); y = r.randrange(len(R)); f = r.choice((0.2, 0.8))
        if k < number: return y + 1, -2.5
        if k < number + below: return len(R) + r.randint(1, 2), r.randint(0, 8) + f
        if k < number + below + 0.08: return y + 1, R[y] + r.randint(3, 10) + f
        return y + 1, r.randint(0, max(1, min(44, R[y] + 1))) + f
    def mouse(self, mods='-', count=1, points=1, number=0.1, below=0.08):
        p = [self.point(number, below) for _ in range(points)]
        self.lines.append('mouse\t%s\t%d\t%s' % (mods, count, ';'.join('%d,%.1f' % q for q in p)))
    def mac(self, s): self.lines.append('mac\t' + s)
    def save(self):
        with open(os.path.join(out, self.name + '.tsv'), 'w', encoding='utf-8', newline='\n') as f: f.write('\n'.join(self.lines) + '\n')
        print('%-4s %d 組 %d 操作' % (self.name, self.n, sum(l.startswith(('mouse', 'mac')) for l in self.lines)))
NODROP = (('Common', 'bUseOLE_DropSource', '0'),)
# 1. 1 回の操作だけ（クリック・ダブル・トリプル・クアドラプル・ドラッグ・行番号・矩形）
g = Gen('s', 1, NODROP)
for _ in range(1000):
    g.start(); k = g.r.random()
    if k < 0.30: g.mouse(count=1)
    elif k < 0.50: g.mouse(count=2)
    elif k < 0.58: g.mouse(count=3)
    elif k < 0.62: g.mouse(count=g.r.choice((4, 5)))
    elif k < 0.72: g.mouse(count=1, points=g.r.choice((2, 3)))
    elif k < 0.82: g.mouse(count=2, points=g.r.choice((2, 3)))
    elif k < 0.88: g.mouse(count=3, points=g.r.choice((2, 3)))
    elif k < 0.94: g.mouse('A', 1, g.r.choice((1, 2, 2)))
    else: g.mouse(count=1, points=g.r.choice((2, 3)), number=1.0)
g.save()
# 2. ⇧ を押しながらのクリック・ドラッグ（選択のない所から、前の操作の続き）
g = Gen('h', 2, NODROP)
for _ in range(900):
    g.start()
    if g.r.random() < 0.7: g.mouse(count=g.r.choice((1, 1, 1, 2, 3)), points=g.r.choice((1, 1, 2)))
    for _ in range(g.r.randint(1, 3)): g.mouse('S', g.r.choice((1, 1, 1, 1, 2, 3)), g.r.choice((1, 1, 1, 2)), number=0.15)
g.save()
# 3. 既定の設定（選択の中を押すとドラッグ）で、クリックだけ。選択の中のクリックも入る
g = Gen('c', 3)
for _ in range(700):
    g.start(g.r.choice('AABCC')); g.mouse(count=g.r.choice((2, 3, 4)), below=0) if g.r.random() < 0.4 else g.mac(g.r.choice(('Editor.SelectAll()', 'Editor.GoFileEnd_Sel()', 'Editor.Down_Sel()', 'Editor.GoLineEnd_Sel(0)', 'Editor.WordRight_Sel()')))
    for _ in range(g.r.randint(1, 3)): g.mouse(g.r.choice('---SA'), g.r.choice((1, 1, 1, 2, 3)))
g.save()
# 4. マウスの操作のあとのキーの命令（覚えている桁・起点）
KEYS = ['Editor.%s()' % x for x in 'Up Down Left Right WordLeft WordRight Up_Sel Down_Sel Left_Sel Right_Sel WordLeft_Sel WordRight_Sel GoFileTop_Sel GoFileEnd_Sel Delete DeleteBack Copy Cut CutLine DeleteLine DuplicateLine IndentTab UnindentTab BracketPair SelectWord'.split()] \
    + ['Editor.%s(0)' % x for x in 'GoLineTop GoLineEnd GoLineTop_Sel GoLineEnd_Sel SelectLine Paste PasteBox'.split()] + ['Editor.InsText("Z")', 'Editor.Char(97)', 'Editor.InsText("あ\\r\\n")']
g = Gen('k', 4, NODROP)
for _ in range(900):
    g.start(); k = g.r.random()
    if k < 0.5: g.mouse(count=1)
    elif k < 0.7: g.mouse(count=1, points=2)
    elif k < 0.8: g.mouse(count=2)
    elif k < 0.86: g.mouse(count=3)
    else: g.mouse('A', 1, 2)
    for _ in range(g.r.randint(1, 3)): g.mac(g.r.choice(KEYS))
    if g.r.random() < 0.3: g.mouse(count=1); g.mac(g.r.choice(KEYS))
g.save()
# 5. Ctrl（Mac 版は ⌘）＋クリック・ドラッグ：単語の単位（原版のヘルプ「マウスによる範囲選択」）
g = Gen('w', 5, NODROP)
for _ in range(250):
    g.start(g.r.choice('AABC')); g.mouse(g.r.choice(('C', 'C', 'SC')), 1, g.r.choice((1, 1, 2)))
    if g.r.random() < 0.4: g.mouse(g.r.choice(('S', 'SC')), 1, g.r.choice((1, 2)))
g.save()
