#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
# SPDX-License-Identifier: Zlib
"""第 69 步（再一次全面对照）：compare69-windows（windows-dump69.ps1 とマクロ）と compare69-mac（Step69DumpTests とマクロ）を比べる。

使い方: compare69.py <compare69-windows> <compare69-mac> <Mac の roundtrip.ini> <出力フォルダー>
出力：
  ini.tsv                ：全部のキーを変えた sakura.ini を読んで書き出したものの違い（compare64/compare_ini.py）
  macro-<名前>.tsv       ：マクロの結果の違い（compare64/compare_macro.py）
  menu-<状態>.tsv        ：状態ごとのメインメニューの違い（compare64/compare_menu.py。ショートカットの表示の違いは除く）
  commands.tsv           ：命令の後の状態の違い（項目ごと）
  commands-side.txt      ：命令の後の状態を両方並べたもの
  summary.txt            ：数
差は失敗にしない（差異表 macos/docs/phase5-step69.md に書く）。
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
C64 = os.path.join(HERE, "..", "compare64")


def run(script, *args):
    r = subprocess.run([sys.executable, os.path.join(C64, script)] + list(args), capture_output=True, text=True)
    return r.stdout + (("\n# stderr: " + r.stderr) if r.returncode else "")


def blocks(path):
    """commands.txt を命令ごとの行に分ける"""
    d, cur = {}, None
    if not os.path.exists(path):
        return d
    for line in open(path, encoding="utf-8-sig"):
        line = line.rstrip("\n")
        if line.startswith("== "):
            cur = line[3:]
            d[cur] = []
        elif cur:
            d[cur].append(line)
    return d


# 窓口の中の見えている部品のクラス → 意味（Windows・Mac）
BARS = {
    "toolbar": (["ReBarWindow32"], ["EditorToolbarView"]),
    "statusbar": (["msctls_statusbar32"], ["StatusBarView"]),
    "tabbar": (["SakuraTabWnd", "CTabWnd", "TabWnd"], ["TabBarView"]),
    "funckey": (["SakuraFuncKeyWnd", "CFuncKeyWnd", "FuncKeyWnd"], ["FunctionKeyBarView"]),
    "minimap": (["SakuraMiniMap"], ["MiniMapView"]),
    "ruler": ([], ["RulerView"]),
}


def kids(s):
    d = {}
    for part in s.split(","):
        if ":" in part:
            k, _, n = part.rpartition(":")
            d[k] = int(n)
    return d


def normalize(lines, windows):
    """状態の行を項目（名前 → 値）にする"""
    out = {}
    eds = [l for l in lines if l.startswith("editor ")]
    out["editors"] = str(len(eds))
    for i, l in enumerate(eds):
        f = dict(re.findall(r"(\w+)=((?:[^ \\]|\\.)*)", l))
        title = f.get("title", "")
        name = re.sub(r"^(\S+?)(?:\s|$).*", r"\1", title.replace("\\\\", "/").split("/")[-1])
        p = "editor%d" % i
        out[p + ".file"] = name
        for k in ("fg", "zoomed", "iconic", "topmost"):
            out[p + "." + k] = f.get(k, "?")
        out[p + ".frac"] = f.get("frac", "?")
        kd = kids(f.get("kids", ""))
        for bar, (wn, mn) in BARS.items():
            names = wn if windows else mn
            if names:
                out[p + "." + bar] = str(int(any(kd.get(n, 0) for n in names)))
        out[p + ".panes"] = str(sum(v for k, v in kd.items() if (k.startswith("SakuraView") if windows else k == "EditorTextView")))
    others = [l for l in lines if l.startswith("window ")]
    out["dialogs"] = " | ".join(sorted(re.sub(r" class=\S+", "", l)[7:] for l in others)) or "-"
    clip = [l for l in lines if l.startswith("clipboard=")]
    out["clipboard"] = clip[0][10:] if clip else "?"
    return out


def main():
    win, mac, mac_ini, outdir = sys.argv[1:5]
    os.makedirs(outdir, exist_ok=True)
    summary = []

    def save(name, text):
        with open(os.path.join(outdir, name), "w", encoding="utf-8") as fp:
            fp.write(text)
        n = max(0, len([l for l in text.splitlines() if l and not l.startswith("#")]) - 1)
        summary.append("%s\t%d" % (name, n))

    if os.path.exists(os.path.join(win, "roundtrip.ini")) and os.path.exists(mac_ini):
        save("ini.tsv", run("compare_ini.py", os.path.join(win, "roundtrip.ini"), mac_ini))
    else:
        summary.append("ini.tsv\tmissing")

    for name in sorted(os.listdir(os.path.join(win, "macros"))) if os.path.isdir(os.path.join(win, "macros")) else []:
        w = os.path.join(win, "macros", name, name + ".txt")
        m = os.path.join(mac, "macros", name, name + ".txt")
        if os.path.exists(w) and os.path.exists(m):
            save("macro-%s.tsv" % name, run("compare_macro.py", w, m))
        else:
            summary.append("macro-%s\tmissing win=%s mac=%s" % (name, os.path.exists(w), os.path.exists(m)))

    mdir = os.path.join(win, "menus")
    for name in sorted(os.listdir(mdir)) if os.path.isdir(mdir) else []:
        state = name[:-4]
        w, m = os.path.join(mdir, name), os.path.join(mac, "menus", name)
        if not os.path.exists(m):
            summary.append("menu-%s\tmissing mac" % state)
            continue
        text = run("compare_menu.py", w, m, state)
        text = "\n".join(l for l in text.splitlines() if not l.endswith("\tkey"))
        save("menu-%s.tsv" % state, text + "\n")

    wb, mb = blocks(os.path.join(win, "commands.txt")), blocks(os.path.join(mac, "commands.txt"))
    side, diff = [], ["command\tfield\twindows\tmac"]
    for name in list(wb) + [n for n in mb if n not in wb]:
        side.append("== " + name)
        side += ["  W " + l for l in wb.get(name, ["(none)"])]
        side += ["  M " + l for l in mb.get(name, ["(none)"])]
        a, b = normalize(wb.get(name, []), True), normalize(mb.get(name, []), False)
        for k in list(a) + [k for k in b if k not in a]:
            if k.endswith(".frac"):
                continue
            if a.get(k, "-") != b.get(k, "-"):
                diff.append("%s\t%s\t%s\t%s" % (name, k, a.get(k, "-"), b.get(k, "-")))
    save("commands-side.txt", "\n".join(side) + "\n")
    save("commands.tsv", "\n".join(diff) + "\n")

    with open(os.path.join(outdir, "summary.txt"), "w", encoding="utf-8") as fp:
        fp.write("\n".join(summary) + "\n")
    print("\n".join(summary))


if __name__ == "__main__":
    main()
