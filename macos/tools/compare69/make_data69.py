#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
# SPDX-License-Identifier: Zlib
"""第 69 步（再一次全面对照）：マクロ WindowsCompare69F.js が開くデータを作る。

macos/app/Tests/MacroSamples/compare64-data/io69/・display/ に書く（Mac 版の Step64DumpTests と Windows 版の compare69-windows が同じものを使う）。
文字コードの宣言（coding:・meta charset・XML 宣言）、短くて判別しにくい文字、NUL、UTF-32、長い行、CR だけの改行など。
用法: make_data69.py [--check]
"""
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT = os.path.join(ROOT, "macos", "app", "Tests", "MacroSamples", "compare64-data", "io69")
JA = "日本語のテキスト、カタカナ、漢字"


def files():
    f = {}
    f["coding-euc.py"] = ("# -*- coding: euc-jp -*-\r\nprint('" + JA + "')\r\n").encode("euc_jp")
    f["coding-sjis.rb"] = ("# coding: shift_jis\r\nputs '" + JA + "'\r\n").encode("cp932")
    f["meta-sjis.html"] = ("<html><head><meta charset=\"Shift_JIS\"></head>\r\n<body>" + JA + "</body></html>\r\n").encode("cp932")
    f["meta-euc.html"] = ("<html><head><meta http-equiv=\"Content-Type\" content=\"text/html; charset=EUC-JP\"></head>\r\n<body>" + JA + "</body></html>\r\n").encode("euc_jp")
    f["decl-euc.xml"] = ("<?xml version=\"1.0\" encoding=\"EUC-JP\"?>\r\n<a>" + JA + "</a>\r\n").encode("euc_jp")
    f["decl-utf8-but-sjis.xml"] = ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\r\n<a>" + JA + "</a>\r\n").encode("cp932")
    f["short-sjis.txt"] = "漢字".encode("cp932")
    f["short-euc.txt"] = "漢字".encode("euc_jp")
    f["short-utf8.txt"] = "漢字".encode("utf-8")
    f["hankana-sjis.txt"] = "ｱｲｳｴｵ".encode("cp932")
    f["ascii.txt"] = b"plain ascii only\r\nsecond line\r\n"
    f["nulchar.txt"] = b"before\x00after\r\nline2\x00\x00end\r\n"
    f["utf32le-bom.txt"] = b"\xff\xfe\x00\x00" + ("UTF-32 " + JA + "\r\n").encode("utf-32-le")
    f["utf32be-bom.txt"] = b"\x00\x00\xfe\xff" + ("UTF-32 " + JA + "\r\n").encode("utf-32-be")
    f["utf16le-nobom.txt"] = ("UTF-16 " + JA + "\r\n").encode("utf-16-le")
    f["cr-only.txt"] = "line1\rline2 日本\rline3\r".encode("utf-8")
    f["long-line.txt"] = (("0123456789abcdefghij" * 250) + "\r\nshort\r\n").encode("utf-8")
    f["control-chars.txt"] = "tab\there\x0bvt\x0cff\x1bESC\x7fDEL\r\n".encode("utf-8")
    f["path-test.txt"] = "path test\r\n".encode("utf-8")
    f["bom-utf8-sjis-like.txt"] = b"\xef\xbb\xbf" + "漢字".encode("utf-8") + b"\r\n"
    f["latin1-like.txt"] = "café déjà vu – “quotes” ÿ\r\n".encode("cp1252")
    return f


def display_files():
    """編集画面の見た目を比べる文書（compare69-display.txt）。UTF-8・CRLF"""
    cpp = [
        "// コメント comment TODO: 日本語",
        "#include <stdio.h>",
        "/* block",
        "   comment */",
        "int main(void)",
        "{",
        "\tprintf(\"文字列 %d\\n\", 123);\t// tab before comment",
        "\tchar c = 'x';  \t  ",
        "\tif (a == 0x1F && b[3] > 1.5e3) { return -1; }",
        "\u3000全角スペース\u3000と\tTAB\tと 半角 スペース",
        "http://example.com/ mail@example.com",
        "\tvery long line " + "abcdefghij " * 12 + "end",
        "}",
    ]
    txt = [
        "日本語の文章です。句読点、括弧「かぎ」（まる）を含みます。",
        "半角ｶﾀｶﾅ、全角英数ＡＢＣ１２３、記号①Ⅱ～－∥￢♪㈱",
        "絵文字😀 𠮷野家 é ß café",
        "\t先頭のTAB\tと途中のTAB",
        "　全角スペースで始まる行　",
        "行末に空白   ",
        "とても長い行：" + "あいうえお、かきくけこ。" * 8 + "おわり",
        "",
        "┌─┬─┐│罫線│├─┼─┤",
        "URL https://example.com/path?q=1 と mail@example.com",
    ]
    html = [
        "<!DOCTYPE html>",
        "<html lang=\"ja\">",
        "<!-- comment コメント -->",
        "<head><meta charset=\"UTF-8\"><title>表題</title></head>",
        "<body class=\"main\" id='x'>",
        "\t<p>本文 &amp; &lt;tag&gt; &#x3042;</p>",
        "\t<a href=\"https://example.com/\">link</a>",
        "</body>",
        "</html>",
    ]
    return {name: ("\r\n".join(lines) + "\r\n").encode("utf-8-sig") for name, lines in
            (("display.cpp", cpp), ("display.txt", txt), ("display.html", html))}


def main():
    check = "--check" in sys.argv
    ng = 0
    os.makedirs(OUT, exist_ok=True)
    for name, data in sorted(files().items()):
        path = os.path.join(OUT, name)
        if check:
            if not os.path.exists(path) or open(path, "rb").read() != data:
                print("differs:", path)
                ng = 1
        else:
            with open(path, "wb") as fp:
                fp.write(data)
    disp = os.path.join(OUT, "..", "display")
    os.makedirs(disp, exist_ok=True)
    for name, data in sorted(display_files().items()):
        path = os.path.join(disp, name)
        if check:
            if not os.path.exists(path) or open(path, "rb").read() != data:
                print("differs:", path)
                ng = 1
        else:
            with open(path, "wb") as fp:
                fp.write(data)
    list_path = os.path.join(OUT, "..", "io69-list.txt")
    text = "\r\n".join(sorted(n for n in files() if n != "path-test.txt")) + "\r\n"
    if check:
        if open(list_path, "rb").read() != text.encode():
            print("differs:", list_path)
            ng = 1
    else:
        with open(list_path, "wb") as fp:
            fp.write(text.encode())
    return ng


if __name__ == "__main__":
    sys.exit(main())
