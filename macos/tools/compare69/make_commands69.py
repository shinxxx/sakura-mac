#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
# SPDX-License-Identifier: Zlib
"""第 69 步：命令の実際の動作を窓口の状態で比べる命令の一覧（compare69-commands.txt）を作る。

第 64 步で「メニューの有無・灰色・名前だけ比べた」命令のうち、マクロでは結果が見えないもの（窓口・バー・対話框・分割・
タブ・ウィンドウの並べ方等）。Windows 版（windows-dump69.ps1）は WM_COMMAND、Mac 版（Step69DumpTests）は CommandTable.perform で
実行して、窓口・対話框・バー・クリップボードの状態を書く。
行の形：名前 機能番号 開く文書（one：sample.cpp、three：sample.cpp・a.txt・b.txt）
用法: make_commands69.py [--check]
"""
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT = os.path.join(ROOT, "macos", "app", "Tests", "MacroSamples", "compare69-commands.txt")

ONE = """F_FILENEW F_FILENEW_NEWWINDOW F_FILESAVEAS_DIALOG F_FILECLOSE F_FILECLOSE_OPEN F_FILESAVECLOSE F_FILESAVEALL F_FILESAVE_QUIET
F_FILEOPEN F_FILEOPEN_DROPDOWN F_FILE_REOPEN F_PRINT F_PRINT_PREVIEW F_OPEN_HfromtoC F_VIEWMODE
F_AUTOSCROLL F_SEARCH_BOX F_GREP F_GREP_REPLACE F_OUTLINE_TOGGLE F_TAGJUMPBACK F_DIRECT_TAGJUMP F_TAGJUMP_CLOSE
F_ISEARCH_NEXT F_ISEARCH_PREV F_ISEARCH_REGEXP_NEXT F_ISEARCH_REGEXP_PREV F_ISEARCH_MIGEMO_NEXT F_ISEARCH_MIGEMO_PREV
F_SHOWTOOLBAR F_SHOWFUNCKEY F_SHOWSTATUSBAR F_SHOWTAB F_SHOWMINIMAP F_FONT F_SETFONTSIZEUP F_SETFONTSIZEDOWN
F_TMPWRAPNOWRAP F_TMPWRAPSETTING F_TMPWRAPWINDOW F_WRAPWINDOWWIDTH
F_TYPE_LIST F_OPTION_TYPE F_TYPE_SCREEN F_TYPE_COLOR F_TYPE_WINDOW F_TYPE_HELPER F_TYPE_REGEX_KEYWORD F_TYPE_KEYHELP
F_OPTION F_OPTION_GENERAL F_OPTION_WINDOW F_OPTION_EDIT F_OPTION_FILE F_OPTION_BACKUP F_OPTION_FORMAT F_OPTION_GREP
F_OPTION_KEYBIND F_OPTION_CUSTMENU F_OPTION_TOOLBAR F_OPTION_KEYWORD F_OPTION_HELPER F_OPTION_MACRO F_OPTION_FNAME
F_OPTION_TAB F_OPTION_STATUSBAR F_OPTION_PLUGIN F_OPTION_MAINMENU F_FAVORITE
F_RECKEYMACRO F_SAVEKEYMACRO F_LOADKEYMACRO F_EXECEXTMACRO F_EXECKEYMACRO
F_SPLIT_V F_SPLIT_H F_SPLIT_VH F_WINMAXIMIZE F_WINMINIMIZE F_TOPMOST F_MAXIMIZE_V F_MAXIMIZE_H F_WIN_OUTPUT
F_HOKAN F_TOGGLE_KEY_SEARCH F_HELP_CONTENTS F_HELP_SEARCH F_MENU_ALLFUNC F_ABOUT F_BIND_WINDOW
F_SEARCH_DIALOG F_REPLACE_DIALOG F_JUMP_DIALOG F_OUTLINE F_FILETREE F_BOOKMARK_VIEW F_COMPARE F_DIFF_DIALOG
F_CTRL_CODE_DIALOG F_CHG_CHARSET F_PROPERTY_FILE F_PROFILEMGR F_DLGWINLIST F_PRINT_PAGESETUP
F_INS_FILE_USED_RECENTLY F_INS_FOLDER_USED_RECENTLY F_BASE64DECODE F_UUDECODE F_CREATEKEYBINDLIST"""
THREE = """F_WINCLOSE F_WIN_CLOSEALL F_CASCADE F_TILE_V F_TILE_H F_NEXTWINDOW F_PREVWINDOW F_WINLIST F_MINIMIZE_ALL
F_WINRESTORE F_GROUPCLOSE F_NEXTGROUP F_PREVGROUP F_TAB_MOVERIGHT F_TAB_MOVELEFT F_TAB_SEPARATE F_TAB_JOINTNEXT
F_TAB_JOINTPREV F_TAB_CLOSEOTHER F_TAB_CLOSELEFT F_TAB_CLOSERIGHT F_EXITALLEDITORS"""


def codes():
    src = open(os.path.join(ROOT, "sakura_core", "Funccode_x.hsrc"), encoding="utf-8-sig").read()
    return {m.group(1): int(m.group(2)) for m in re.finditer(r"^(F_\w+)\s*=\s*(\d+)", src, re.M)}


def text():
    c = codes()
    lines = ["# 第 69 步：make_commands69.py が作る（名前 機能番号 開く文書）"]
    for group, names in (("one", ONE), ("three", THREE)):
        for n in names.split():
            if n not in c:
                raise SystemExit("unknown function: " + n)
            lines.append("%s %d %s" % (n, c[n], group))
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    t = text()
    if "--check" in sys.argv:
        ok = os.path.exists(OUT) and open(OUT, encoding="utf-8").read() == t
        print("ok" if ok else "differs: " + OUT)
        sys.exit(0 if ok else 1)
    open(OUT, "w", encoding="utf-8").write(t)
    print(OUT, t.count("\n") - 1)
