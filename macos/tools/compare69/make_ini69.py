#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
# SPDX-License-Identifier: Zlib
"""第 69 步（再一次全面对照）：sakura.ini の全部のキーの値を既定から変えた perturbed.ini を作る。

元は Windows 版 v2.4.3 が最初の起動で書く sakura.ini（compare64-windows/default.ini）。
Windows 版（compare69-windows）と Mac 版（核心库测试 MacEnvTest.Step69PerturbedIniRoundTrip）がこれを読んで書き出し、
キーごとに比べる（compare64/compare_ini.py）。読み方（範囲の制限・既定値への戻し）・書き方の違いが分かる。
変え方：
  0/1 の数 → 反対、ほかの数 → +1（負は -1）、色（C[xxx]=表示,太字,文字色,背景色,下線）→ 各値を反転・色を少しずらす、
  数の並び（lf・nInts 等）→ 最後の数を変える、KeyBind → 最初の 2 つの機能を入れ替え、文字 → 末尾に「Z」（空は「Z」）。
  [Other]（版）・履歴の節・配列の個数（nToolBarButtonNum 等）は変えない（構造が変わって比べられなくなる）。
用法: make_ini69.py <Windows の default.ini> > perturbed.ini
"""
import re
import sys

KEEP_SECTIONS = {"Other", "MRU", "Keys", "Cmd", "Grep", "Plugin", "MainMenu"}
KEEP_KEYS = {"szLanguageDll", "ArrNum", "nTypesCount", "nToolBarButtonNum", "nMainMenuNum", "nKeyWordSetNum", "nFileTreeItemCount",
             "nCurDirArrNum", "nCmdArrNum", "nKeyNameArrNum"}
KEEP_PATTERN = re.compile(r"^_.*_Counts$|^nCustMenuItemNum|^nCustMenuItemNumArr|ItemNum|^szKeyWordSetName|^nKeyWordSetIdx|^nCMIN\[|^nKWN\[|^nCurrentKeyWordSetIdx")


def flip(v):
    return "1" if v == "0" else "0" if v == "1" else str(int(v) + (1 if int(v) >= 0 else -1))


def perturb(section, key, value):
    if section in KEEP_SECTIONS or key in KEEP_KEYS or KEEP_PATTERN.search(key):
        return value
    if re.fullmatch(r"-?\d+", value):
        return flip(value)
    m = re.fullmatch(r"([01]),([01]),([0-9a-f]{6}),([0-9a-f]{6}),([01])", value)
    if key.startswith("C[") and m:
        a, b, fg, bg, u = m.groups()
        shift = lambda c: "%06x" % ((int(c, 16) ^ 0x101010) & 0xffffff)
        return ",".join([flip(a), flip(b), shift(fg), shift(bg), flip(u)])
    if key.startswith("KeyBind["):
        parts = value.split(",")
        if len(parts) >= 3:
            parts[1], parts[2] = parts[2], parts[1]
        return ",".join(parts)
    if re.fullmatch(r"-?\d+(,-?\d+)+", value):
        parts = value.split(",")
        parts[-1] = flip(parts[-1])
        return ",".join(parts)
    if value == "":
        return "Z"
    return value + "Z"


def main():
    raw = open(sys.argv[1], "rb").read()
    text = raw.decode("utf-8-sig")
    out = []
    section = ""
    for line in text.split("\r\n"):
        m = re.fullmatch(r"\[(.*)\]", line)
        if m:
            section = m.group(1)
            out.append(line)
            continue
        if "=" in line and not line.startswith(";"):
            key, _, value = line.partition("=")
            out.append(key + "=" + perturb(section, key, value))
        else:
            out.append(line)
    sys.stdout.buffer.write(b"\xef\xbb\xbf" + "\r\n".join(out).encode("utf-8"))


if __name__ == "__main__":
    main()
