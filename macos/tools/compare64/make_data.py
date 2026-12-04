#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
# SPDX-License-Identifier: Zlib
"""第 64 步（和 Windows 版全面对照）：マクロ WindowsCompare64*.js が開くデータを作る。

macos/app/Tests/MacroSamples/compare64-data/ に書く（Mac 版の Step64DumpTests と Windows 版の compare64-windows が同じものを使う）。
  io/       ：文字コード・改行・BOM の違うテキスト（WindowsCompare64F.js が開いて別の文字コード・改行で保存する）
  diff-b.txt：DIFF差分表示の相手
用法: make_data.py [--check]
"""
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT = os.path.join(ROOT, "macos", "app", "Tests", "MacroSamples", "compare64-data")

ASCII = "ASCII abc 123 ~\\ !\"#$%&'()*+,-./"
JA = "日本語ひらがなカタカナ漢字"
HANKANA = "半角ｶﾀｶﾅ ｶﾞﾊﾟｰ｡｢｣"
SYMBOLS = "記号①Ⅱ～－∥￢♪㈱"			# CP932 の機種依存文字・SJIS と Unicode の対応の違うもの
GREEK = "ΑΒΓαβγ АБВабв"
EMOJI = "絵文字😀 𠮷野家 é ß"			# サロゲートペア・BMP 外
LATIN = "café naïve ÿ €"


def lines_bytes(lines, codec, eol, bom=b""):
    return bom + eol.join(lines).encode(codec) + eol.encode(codec)


def cesu8(text):
    out = bytearray()
    for ch in text:
        cp = ord(ch)
        if cp >= 0x10000:
            cp -= 0x10000
            for unit in (0xD800 + (cp >> 10), 0xDC00 + (cp & 0x3FF)):
                out += chr(unit).encode("utf-8", "surrogatepass")
        else:
            out += ch.encode("utf-8")
    return bytes(out)


def files():
    f = {}
    sj = [ASCII, JA, HANKANA, SYMBOLS, GREEK]
    f["sjis-crlf.txt"] = lines_bytes(sj, "cp932", "\r\n")
    f["sjis-lf.txt"] = lines_bytes(sj, "cp932", "\n")
    f["sjis-cr.txt"] = lines_bytes(sj, "cp932", "\r")
    f["euc-crlf.txt"] = lines_bytes([ASCII, JA, HANKANA, GREEK], "euc_jp", "\r\n")
    f["jis-crlf.txt"] = lines_bytes([ASCII, JA, GREEK], "iso2022_jp", "\r\n")
    allu = [ASCII, JA, HANKANA, SYMBOLS, GREEK, EMOJI, LATIN]
    f["utf8-crlf.txt"] = lines_bytes(allu, "utf-8", "\r\n")
    f["utf8-lf.txt"] = lines_bytes(allu, "utf-8", "\n")
    f["utf8bom-crlf.txt"] = lines_bytes(allu, "utf-8", "\r\n", b"\xef\xbb\xbf")
    f["utf16le-crlf.txt"] = lines_bytes(allu, "utf-16-le", "\r\n", b"\xff\xfe")
    f["utf16be-crlf.txt"] = lines_bytes(allu, "utf-16-be", "\r\n", b"\xfe\xff")
    f["utf7-crlf.txt"] = lines_bytes([ASCII, JA, GREEK], "utf-7", "\r\n")
    f["cesu8-crlf.txt"] = cesu8("\r\n".join(allu) + "\r\n")
    f["latin1-crlf.txt"] = lines_bytes([ASCII, LATIN.replace(" €", "")], "latin-1", "\r\n")
    f["mixed-eol.txt"] = ("a CRLF\r\nb LF\nc CR\rd CRLF\r\ne NEL\u0085f LS g PS h end").encode("utf-8")
    f["noeol.txt"] = "last line without eol あ".encode("utf-8")
    f["empty.txt"] = b""
    f["bom-only.txt"] = b"\xef\xbb\xbf"
    f["tabs.txt"] = "\tTAB\t途中\tの\tTAB\r\n    space 4\r\n\t \t mixed\r\n".encode("utf-8")
    return {"io/" + k: v for k, v in f.items()}


def all_files():
    f = files()
    f["diff-b.txt"] = "line 1\r\nline 2 changed\r\nline 3\r\nadded\r\nline 5\r\n".encode("utf-8")
    f["io-list.txt"] = ("\n".join(sorted(k[3:] for k in files())) + "\n").encode("utf-8")
    return f


def main():
    check = "--check" in sys.argv
    ng = 0
    for name, data in sorted(all_files().items()):
        path = os.path.join(OUT, name)
        if check:
            if not os.path.exists(path) or open(path, "rb").read() != data:
                print("NG:", path); ng = 1
            continue
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as fp:
            fp.write(data)
    return ng


if __name__ == "__main__":
    sys.exit(main())
