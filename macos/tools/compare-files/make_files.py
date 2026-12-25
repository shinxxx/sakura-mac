#!/usr/bin/env python3
"""文字コードの対照用のでたらめなファイルを作る。使い方: make_files.py <出力フォルダー> <種> [数=60]
f<番号>.a（自動判別で開く）と f<番号>.b（同じ中身。文字コードを指定して開く。codes.txt に番号）を作る。どちらの OS でも同じバイトになる。"""
import hashlib, os, random, sys
out, seed, n = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]) if len(sys.argv) > 3 else 60
r = random.Random(seed * 15485863); os.makedirs(out, exist_ok=True)
W = ['abc', 'Hello', 'if (a) {', 'x=1;', ' ', '  ', '\t', ',', '.', '"', "'", '+', '-', '~', '\\', '/', '<a>', '&amp;', '+AGE-', '=?', '123', '日本語', 'あいう', 'カタカナ', 'ｱｲｳﾞ', 'ＡＢＣ', '漢字', '表示', 'ソ能予', '―～∥－￠￡￢', '①②Ⅰ㈱', '髙﨑', '、。', '「」', '　', '한국', '中文', '简体', 'é', 'ñü', '€', '™', '©', 'ÿ', '\u0080', '\u00a0', '𠮷', '😀', 'か\u3099', '\ufeff', '\u200b', '\u2028', '\u2029', '\u0085', '\x00', '\x01', '\x1b', '\x0c', '\x0b', '\x7f', 'charset=utf-8', '<?xml version="1.0" encoding="Shift_JIS"?>', '<meta charset="euc-jp">', '# -*- coding: utf-8 -*-', '// vim: fileencoding=cp932', '@charset "utf-8";']
JP = [w for w in W if not any(ord(c) < 0x20 or c in '\ufeff\u200b\u2028\u2029\u0085\u0080\u00a0' for c in w)]
def cesu(s): return ''.join(s).encode('utf-16-be', 'surrogatepass')
def cesu8(s):
    b = s.encode('utf-16-be', 'surrogatepass'); return b''.join(chr(b[i] << 8 | b[i + 1]).encode('utf-8', 'surrogatepass') for i in range(0, len(b), 2))
ENC = [('sjis', lambda s: s.encode('cp932', 'ignore')), ('euc', lambda s: s.encode('euc_jp', 'ignore')), ('jis', lambda s: s.encode('iso2022_jp', 'ignore')), ('jisext', lambda s: s.encode('iso2022_jp_ext', 'ignore')), ('utf8', lambda s: s.encode('utf-8')), ('utf8', lambda s: s.encode('utf-8')),
       ('utf8bom', lambda s: b'\xef\xbb\xbf' + s.encode('utf-8')), ('utf16le', lambda s: s.encode('utf-16-le')), ('utf16lebom', lambda s: b'\xff\xfe' + s.encode('utf-16-le')), ('utf16be', lambda s: s.encode('utf-16-be')), ('utf16bebom', lambda s: b'\xfe\xff' + s.encode('utf-16-be')),
       ('cesu8', cesu8), ('latin1', lambda s: s.encode('cp1252', 'ignore')), ('gb', lambda s: s.encode('gb18030', 'ignore')), ('big5', lambda s: s.encode('big5', 'ignore')), ('kr', lambda s: s.encode('euc_kr', 'ignore')), ('utf32', lambda s: b'\xff\xfe\x00\x00' + s.encode('utf-32-le')), ('eucms', lambda s: s.encode('eucjis2004', 'ignore'))]
def text():
    eol = r.choice(['\r\n', '\r\n', '\n', '\r', None]); pool = r.choice([W, JP, JP, r.sample(W, 6), r.sample(JP, 5)]); s = ''
    for _ in range(r.choice([0, 1, 1, 2, 3, 4, 6, 9])):
        s += ''.join(r.choice(pool) for _ in range(r.choice([0, 1, 2, 3, 5, 8, 14]))) + (eol or r.choice(['\r\n', '\n', '\r', '\n\r', '\r\r\n']))
    return s if r.random() < 0.6 else s.rstrip('\r\n')
SPECIAL = [0x00, 0x0A, 0x0D, 0x1B, 0x20, 0x24, 0x28, 0x2B, 0x2D, 0x40, 0x42, 0x5C, 0x7E, 0x7F, 0x80, 0x81, 0x8E, 0x8F, 0x9F, 0xA0, 0xA1, 0xA4, 0xB1, 0xC0, 0xC2, 0xDF, 0xE0, 0xE3, 0xED, 0xEF, 0xF0, 0xF4, 0xF8, 0xFC, 0xFD, 0xFE, 0xFF]
def damage(b):
    b = bytearray(b)
    for _ in range(r.choice([0, 0, 0, 1, 1, 2, 4])):
        i = r.randint(0, len(b)); k = r.random()
        if k < 0.3 and b: del b[min(i, len(b) - 1)]
        elif k < 0.6: b[i:i] = bytes([r.choice(SPECIAL) if r.random() < 0.7 else r.randint(0, 255)])
        elif k < 0.8 and b: b[min(i, len(b) - 1)] = r.choice(SPECIAL) if r.random() < 0.7 else r.randint(0, 255)
        elif k < 0.9: b = b[:i]
        else: b[i:i] = r.choice([b'\x1b$B', b'\x1b(B', b'\x1b(J', b'\x1b(I', b'\x1b$@', b'\x1b$(D', b'\x1b(', b'\x0e', b'\x0f', b'\xef\xbb\xbf', b'\xff\xfe', b'\xed\xa0\x80', b'\xf4\x90\x80\x80', b'\xc0\x80', b'\x8f\xa1\xa1', b'\x8e\xb1', b'+/v8-', b'+', b'+-', b'&#x3042;'])
    return bytes(b)
def content():
    k = r.random()
    if k < 0.06: return bytes(r.randint(0, 255) for _ in range(r.choice([1, 2, 3, 5, 9, 30, 200])))
    if k < 0.12: return bytes(r.choice(SPECIAL) for _ in range(r.choice([1, 2, 3, 4, 6, 12, 40])))
    if k < 0.15: return damage(r.choice(ENC)[1](text()) + r.choice(ENC)[1](text()))	# 2 つの文字コードが混じったもの
    if k < 0.17: return damage(r.choice(ENC)[1](text() * r.choice([200, 900])))[:r.choice([40000, 70000])]	# 判別に使う長さより長いもの
    return damage(r.choice(ENC)[1](text()))
codes = []; sha = hashlib.sha1()
for i in range(n):
    b = content(); sha.update(b'%d %d\n' % (i, len(b)) + b)
    for x in 'ab':
        with open(os.path.join(out, 'f%d.%s' % (i, x)), 'wb') as f: f.write(b)
    codes.append(r.choice([0, 0, 1, 1, 2, 2, 3, 4, 4, 6, 7, 8]))	# SJIS JIS EUC UTF-16LE UTF-8 UTF-16BE CESU-8 Latin1（UTF-7 は原版が止まることがあるので除く）
with open(os.path.join(out, 'codes.txt'), 'w', newline='\n') as f: f.write('\n'.join(map(str, codes)) + '\n')
print('%03d %s' % (seed, sha.hexdigest()))	# 同じ種なら同じ中身になっているか（Python の版の違いの確認用）
