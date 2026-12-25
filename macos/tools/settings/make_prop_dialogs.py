#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
"""共通設定窗口（计划第 39 步）、タイプ別設定窗口（第 40 步）的各页的布局。

从 sakura_core/sakura_rc.rc 的对话框模板（IDD_PROP_*，和从各页打开的对话框 DIALOGS）取出每个控件的种类、文字、位置（对话框单位），
写成 JSON，App 按它摆放控件（布局、项目、顺序、文字照原版，控件用 Mac 的）。
原版的 rc 改了以后重新运行：python3 make_prop_dialogs.py
（输出 macos/app/Resources/ja.lproj/CommonSettingsDialogs.json、TypeSettingsDialogs.json、
第 42 步的アウトライン解析 OutlineDialogs.json、第 43 步的 Grep GrepDialogs.json、
第 44 步的编辑辅助功能 EditSupportDialogs.json、第 46 步的ファイルの更新 FileSafetyDialogs.json、
第 47 步的印刷 PrintDialogs.json）

第 48 步（界面本地化）：同样从原版的语言包 sakura_lang/sakura_rc_en-US.rc、sakura_rc_zh-CN.rc 生成英文、中文的布局，
写到 Resources/en.lproj/、Resources/zh-Hans.lproj/（日文是 Resources/ja.lproj/，App 的开发语言）。
页的 "title" 是原版属性表的页名（CPropCommon、CPropTypes 的 STR_PROPCOMMON_*、STR_PROPTYPE_*，各语言的字符串表），
"name" 是固定的日文名（App 里找页、辅助功能标识用）。
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(__file__))
from list_common_settings import PAGES, ROOT, CONTROL_RE, read_rc  # noqa: E402
from list_type_settings import TYPE_PAGES  # noqa: E402

RESOURCES = os.path.join(ROOT, "macos", "app", "Resources")

# 第 48 步：各语言的资源文件和输出的子文件夹（Mac 的 .lproj）
LANGUAGES = [
    ("sakura_core/sakura_rc.rc", "ja.lproj"),
    ("sakura_lang/sakura_rc_en-US.rc", "en.lproj"),
    ("sakura_lang/sakura_rc_zh-CN.rc", "zh-Hans.lproj"),
]

# 页 → 原版的页名的字符串（CPropCommon::DoPropertySheet、CPropTypes::DoPropertySheet）
PAGE_TITLES = {
    "IDD_PROP_GENERAL": "STR_PROPCOMMON_GENERAL", "IDD_PROP_WIN": "STR_PROPCOMMON_WINDOW",
    "IDD_PROP_MAINMENU": "STR_PROPCOMMON_MAINMENU", "IDD_PROP_TOOLBAR": "STR_PROPCOMMON_TOOLBAR",
    "IDD_PROP_TAB": "STR_PROPCOMMON_TABS", "IDD_PROP_STATUSBAR": "STR_PROPCOMMON_STATBAR",
    "IDD_PROP_EDIT": "STR_PROPCOMMON_EDITING", "IDD_PROP_FILE": "STR_PROPCOMMON_FILE",
    "IDD_PROP_FNAME": "STR_PROPCOMMON_FILENAME", "IDD_PROP_BACKUP": "STR_PROPCOMMON_BACKUP",
    "IDD_PROP_FORMAT": "STR_PROPCOMMON_FORMAT", "IDD_PROP_GREP": "STR_PROPCOMMON_SEARCH",
    "IDD_PROP_KEYBIND": "STR_PROPCOMMON_KEYS", "IDD_PROP_CUSTMENU": "STR_PROPCOMMON_CUSTMENU",
    "IDD_PROP_KEYWORD": "STR_PROPCOMMON_KEYWORD", "IDD_PROP_HELPER": "STR_PROPCOMMON_SUPPORT",
    "IDD_PROP_MACRO": "STR_PROPCOMMON_MACRO", "IDD_PROP_PLUGIN": "STR_PROPCOMMON_PLUGIN",
    "IDD_PROP_SCREEN": "STR_PROPTYPE_SCREEN", "IDD_PROP_COLOR": "STR_PROPTYPE_COLOR",
    "IDD_PROP_WINDOW": "STR_PROPTYPE_WINDOW", "IDD_PROP_SUPPORT": "STR_PROPTYPE_SUPPORT",
    "IDD_PROP_REGEX": "STR_PROPTYPE_REGEX_KEYWORD", "IDD_PROP_KEYHELP": "STR_PROPTYPE_KEYWORD_HELP",
}

# 从共通設定的页打开的对话框（第 39 步）。名字是模板的 CAPTION
DIALOGS = [
    "IDD_WINPOSSIZE",	# ウィンドウ > 位置と大きさの設定（原版 CDlgWinSize）
]

# アウトライン解析（第 42 步。原版 CDlgFuncList）
OUTLINE_DIALOGS = [
    "IDD_FUNCLIST",
    "IDD_FILETREE",	# ファイルツリー設定（第 43 步。原版 CDlgFileTree）
]

# Grep・Grep置換（第 43 步。原版 CDlgGrep、CDlgGrepReplace、CDlgGrepRunning）
GREP_DIALOGS = [
    "IDD_GREP",
    "IDD_GREP_REPLACE",
    "IDD_GREPRUNNING",
    "IDD_REPLACERUNNING",	# 第 76 步：すべて置換の「置換中」（原版 CDlgCancel）
]

# 编辑辅助功能（第 44 步。原版 CDlgDiff、CDlgCompare、CDlgTagJumpList）
EDIT_SUPPORT_DIALOGS = [
    "IDD_DIFF",
    "IDD_COMPARE",
    "IDD_TAGJUMPLIST",
    "IDD_CTRLCODE",		# 第 57 步：コントロールコードの入力（原版 CDlgCtrlCode）
    "IDD_PROPERTY_FILE",	# 第 58 步：ファイルのプロパティ（原版 CDlgProperty）
    "IDD_WINLIST",		# 第 61 步：ウィンドウ一覧（原版 CDlgWindowList）
    "IDD_FAVORITE",		# 第 63 步：履歴とお気に入りの管理（原版 CDlgFavorite）
    "IDD_PROFILEMGR",	# 第 63 步：プロファイルマネージャ（原版 CDlgProfileMgr）
    "IDD_INPUT1",		# 第 63 步：文字の入力（原版 CDlgInput1：履歴の追加・編集、プロファイル名）
]

# ファイルの安全機能（第 46 步。原版 CDlgFileUpdateQuery）
FILE_SAFETY_DIALOGS = [
    "IDD_FILEUPDATEQUERY",
]

# 印刷（第 47 步。原版 CDlgPrintSetting、CPrintPreview の操作バー、印刷中の CDlgCancel）
PRINT_DIALOGS = [
    "IDD_PRINTSETTING",
    "IDD_PRINTPREVIEWBAR",
    "IDD_PRINTING",
]

# 从タイプ別設定的页打开的对话框（第 40 步）
TYPE_DIALOGS = [
    "IDD_SAMECOLOR",				# カラー > 文字色統一・背景色統一（原版 CDlgSameColor）
    "IDD_DIALOG_KEYWORD_SELECT",	# カラー > 強調キーワード 2～10（原版 CDlgKeywordSelect）
    "IDD_TYPELIST",				# 設定 > タイプ別設定一覧（原版 CDlgTypeList）
    "IDD_TYPE_ASCERTAIN",			# タイプ別設定一覧 > インポート の確認（原版 CDlgTypeAscertain）
]


def text_of(raw):
    """rc 的文字 → 显示的文字：&X 的 & 去掉（&& 是 &），\\n、\\r 是换行，\\\\ 是一个 \\（第 48 步）"""
    s = raw.replace('""', '"').replace("&&", "\0").replace("&", "").replace("\0", "&")
    s = s.replace("\\\\", "\x01")
    s = s.replace("\\r\\n", "\n").replace("\\n", "\n").replace("\\r", "\n").replace("\\t", "\t")
    s = s.replace("\x01", "\\")
    # 記号 1 文字にその記号の快捷字母を付けたもの（中文语言包「@(&@)」「[(&[)」）は記号だけ（日文・英文と同じ。框只有记号的宽度）
    m = re.fullmatch(r"(\W)\(\1\)", s)
    return m.group(1) if m else s


def kind_of(word, cls, style):
    """控件的种类（App 里用的名字）"""
    if word == "CONTROL":
        if cls == "Button":
            if "RADIO" in style:
                return "radio"
            if "CHECKBOX" in style:
                return "check"
            if "GROUPBOX" in style:
                return "group"
            return "button"
        return {
            "msctls_updown32": "spin", "msctls_hotkey32": "hotkey", "SysListView32": "listview",
            "SysTreeView32": "tree", "Static": "label", "msctls_trackbar32": "slider", "msctls_progress32": "progress", "Edit": "edit", "ComboBox": "combo", "ListBox": "list",
        }.get(cls, "unknown")
    return {
        "GROUPBOX": "group", "LTEXT": "label", "RTEXT": "label", "CTEXT": "label", "EDITTEXT": "edit",
        "COMBOBOX": "combo", "LISTBOX": "list", "PUSHBUTTON": "button", "DEFPUSHBUTTON": "button",
        "AUTOCHECKBOX": "check", "CHECKBOX": "check", "AUTORADIOBUTTON": "radio", "RADIOBUTTON": "radio",
        "ICON": "icon",
    }.get(word, "unknown")


# Mac 版で文字を変える控件（原版の名前「サクラエディタ」が App 自身を指している所：App の名前は Sakura Note。
# 第 6 次全面重测、用户 2026-12-19。機能名 F_EXITALL は macos/tools/l10n/rc_supplement.json）：(对话框, 控件的 ID) → 语言 → 文字
MAC_TEXT = {
    ("IDD_PROP_GENERAL", "IDC_CHECK_EXITCONFIRM"): {
        "ja": "Sakura Note の全終了で編集用\nウィンドウを閉じるとき確認(V)",
        "en": "When quitting Sakura Note,\nconfirm closing editor windows(V)",
        "zh": "完全退出 Sakura Note 时\n确认退出(V)",
    },
}


SOURCE_LANG = {"sakura_core/sakura_rc.rc": "ja", "sakura_lang/sakura_rc_en-US.rc": "en", "sakura_lang/sakura_rc_zh-CN.rc": "zh"}


def controls(lines, dialog, lang="ja"):
    start = next(i for i, l in enumerate(lines) if re.match(rf"^{dialog}\s+DIALOG(?:EX)?\b", l))
    size = [int(v) for v in re.findall(r"\d+", lines[start])[-2:]]
    i = start
    while lines[i].strip() != "BEGIN":
        i += 1
    i += 1
    result = []
    while lines[i].strip() != "END":
        line = lines[i]
        while line.rstrip().endswith((",", "|")):
            i += 1
            line = line.rstrip() + " " + lines[i].strip()
        i += 1
        m = CONTROL_RE.match(line)
        if not m:
            continue
        word, raw, cid, rest = m.groups()
        cls = ""
        if word == "CONTROL":
            mc = re.match(r'\s*"(\w+)"\s*,(.*)$', rest)
            cls, rest = (mc.group(1), mc.group(2)) if mc else ("", rest)
        parts = [p.strip() for p in rest.split(",")]
        if word == "ICON" and not raw and parts and not re.fullmatch(r"-?\d+", parts[0]):
            # ICON 图标名,ID,x,y,…（第 47 步的 IDI_PRINTER）：文字是图标的名字
            raw, cid, parts = cid, parts[0], parts[1:]
        # 样式在前（CONTROL），位置是 4 个数；LTEXT 等是位置在前，后面是样式
        nums = [p for p in parts if re.fullmatch(r"-?\d+", p)]
        if len(nums) < 4:
            continue
        if word == "CONTROL":
            style = parts[0]
            x, y, w, h = (int(v) for v in parts[1:5])
        else:
            x, y, w, h = (int(v) for v in parts[:4])
            style = " ".join(parts[4:])
        kind = kind_of(word, cls, style + " " + word)
        if kind == "unknown":
            continue
        c = {"id": cid, "kind": kind, "frame": [x, y, w, h]}
        if raw:
            c["text"] = MAC_TEXT.get((dialog, cid), {}).get(lang, text_of(raw))
        flags = []
        if word == "RTEXT" or "SS_RIGHT" in style or "ES_RIGHT" in style:
            flags.append("right")
        if word == "CTEXT" or re.search(r"SS_CENTER\b", style):
            flags.append("center")
        if "SS_CENTERIMAGE" in style:	# 1 行の文字を枠の上下の真ん中に（左右の SS_CENTER とは別。第 8 次全面测试 D2）
            flags.append("vcenter")
        if "ES_NUMBER" in style:
            flags.append("number")
        if "ES_MULTILINE" in style or "BS_MULTILINE" in style:
            flags.append("multiline")
        if "ES_READONLY" in style:
            flags.append("readonly")
        if "NOT WS_VISIBLE" in style:
            flags.append("hidden")
        if "WS_DISABLED" in style:
            flags.append("disabled")
        if "WS_GROUP" in style and "NOT WS_GROUP" not in style:
            flags.append("group")
        if "SS_SUNKEN" in style or "WS_BORDER" in style and kind == "label":
            flags.append("sunken")
        if "CBS_DROPDOWNLIST" in style:
            flags.append("dropdownlist")
        if "BS_PUSHLIKE" in style:
            flags.append("pushlike")
        if flags:
            c["flags"] = flags
        result.append(c)
    return size, result


def caption(lines, dialog):
    start = next(i for i, l in enumerate(lines) if re.match(rf"^{dialog}\s+DIALOG(?:EX)?\b", l))
    for line in lines[start:]:
        m = re.match(r'^CAPTION\s+"(.*)"', line)
        if m:
            return text_of(m.group(1))
        if line.strip() == "BEGIN":
            break
    return dialog


def dump(pages):
    """一个控件一行（差分好看）"""
    out_lines = []
    for n, page in enumerate(pages):
        head = {k: v for k, v in page.items() if k != "controls"}
        out_lines.append(" " + json.dumps(head, ensure_ascii=False)[:-1] + ', "controls": [')
        rows = [json.dumps(c, ensure_ascii=False) for c in page["controls"]]
        out_lines += ["  " + r + ("," if i + 1 < len(rows) else "") for i, r in enumerate(rows)]
        out_lines.append(" ]}" + ("," if n + 1 < len(pages) else ""))
    return out_lines


# 语言包的对话框里缺少的控件（原版的语言包没有更新）：从日文的模板复制位置，文字用这里的
MISSING_CONTROL_TEXT = {
    "sakura_lang/sakura_rc_zh-CN.rc": {
        # IDD_PROP_KEYWORD 的「OK」「キャンセル」（タイプ別設定から一時適用で開いたときだけ表示。原版 zh-CN は未追加）
        ("IDD_PROP_KEYWORD", "IDOK"): "确定",
        ("IDD_PROP_KEYWORD", "IDCANCEL"): "取消(X)",
    },
}
JA_LINES = None

# 文字列表の訳を直したもの（ページの題名にも使う）
with open(os.path.join(ROOT, "macos", "tools", "l10n", "rc_supplement.json"), encoding="utf-8") as _f:
    SUPPLEMENT = json.load(_f)

# Mac 版で追加した控件（原版の模板にない）。位置は同じページの控件に合わせる（各语言の模板で位置が違う）：
# (对话框, 控件的 ID, 种类, x を借りる控件, この控件の 2 下に置く, 幅, 高さ, 各语言の文字)
MAC_EXTRA_CONTROLS = [
    # ウィンドウ > 基本設定「メニューバー表示(M)」：窓口の中の Windows 版と同じメニューバー（WindowMenuBar.swift）。
    # 「アイコン付きメニュー」の列、「位置と大きさの設定」の下（どの语言でも空いている所）
    ("IDD_PROP_WIN", "IDC_CHECK_DispMENUBAR", "check", "IDC_CHECK_bMenuIcon", "IDC_BUTTON_WINSIZE", 88, 10, {
        "sakura_core/sakura_rc.rc": "メニューバー表示(M)",
        "sakura_lang/sakura_rc_en-US.rc": "Show Menu Bar",
        "sakura_lang/sakura_rc_zh-CN.rc": "显示菜单栏(M)",
    }),
]


def add_mac_controls(source, dialog, items):
    """Mac 版で追加した控件を加える（下に置く控件の直後）"""
    for dlg, cid, kind, x_of, below, w, h, texts in MAC_EXTRA_CONTROLS:
        if dlg != dialog:
            continue
        xs = next(c for c in items if c["id"] == x_of)
        above = next(c for c in items if c["id"] == below)
        y = above["frame"][1] + above["frame"][3] + 2
        control = {"id": cid, "kind": kind, "frame": [xs["frame"][0], y, w, h], "text": texts[source], "flags": ["mac"]}
        items.insert(items.index(above) + 1, control)
    return items


# 原版の語言包の訳で、意味が違うもの（第 8 次全面测试 C18）：(对话框, 日文の文字) → 语言 → 文字。原版のファイルは変えない。
# 文字列表（STRINGTABLE）の訳は macos/tools/l10n/rc_supplement.json
TEXT_FIXES = {
    ("IDD_PROP_GENERAL", "左クリックメニューのショートカットキー(K)"): {"en": "Shortcut Key for the Left-Click Menu"},
    ("IDD_PROP_GENERAL", "少し滑らかにする(S)"): {"en": "Slightly Smooth"},
    ("IDD_PROP_GENERAL", "組み合わせてホイール操作した時\nページスクロールする(J)"): {
        "en": "Scroll by page when the\nwheel is used with(J)", "zh": "和这个键一起转滚轮时\n翻页(J)"},
    ("IDD_PROP_GENERAL", "組み合わせてホイール操作した時\n横スクロールする(H)"): {
        "en": "Scroll sideways when the\nwheel is used with(H)", "zh": "和这个键一起转滚轮时\n横向滚动(H)"},
    ("IDD_PROP_WIN", "グループボタン数(G)"): {"en": "Buttons per Group", "zh": "每组的按钮数(G)"},
    ("IDD_PROP_TAB", "動作モード"): {"en": "Behavior", "zh": "行为"},
    ("IDD_PROP_EDIT", "矩形入力で選択範囲を削除する(G)"): {
        "en": "Typing Deletes the Box Selection(G)", "zh": "框选中打字时删除选中的内容(G)"},
    ("IDD_PROP_BACKUP", "ファイル名の後ろに前回の保存時の日付・時刻を付加したもの(U)"): {
        "en": "Append date/time of the previous save to file name", "zh": "在文件名后加上上次保存的日期和时间(T)"},
    ("IDD_PROP_BACKUP", "リムーバブルメディアのみ(L)"): {"en": "Only for Removable Media", "zh": "仅限可移动介质(M)"},
    ("IDD_PROP_FORMAT", "引用符(Q)"): {"zh": "引用符(Q)"},
    ("IDD_PROP_KEYWORD", "整理(O)"): {"en": "Clean Up"},
    ("IDD_PROFILEMGR", "デフォルト設定にして起動(E)"): {"en": "Set as Default and Start(E)", "zh": "设为默认并启动(E)"},
    ("IDD_FILEUPDATEQUERY", "以後通知メッセージのみ(M)"): {"en": "Only Notify from Now On", "zh": "以后只显示通知(M)"},
    ("IDD_FILEUPDATEQUERY", "以後更新を監視しない(N)"): {"en": "Stop Watching This File", "zh": "以后不再监视更新(N)"},
    ("IDD_GREP", "CP"): {"zh": "代码页(P)"},
    ("IDD_GREP_REPLACE", "CP"): {"zh": "代码页(P)"},
    ("IDD_GREP_REPLACE", "サブフォルダーも検索(S)"): {"en": "Include subfolders"},
    ("IDD_FUNCLIST", "空行を無視する(B)"): {"en": "Ignore Blank Lines", "zh": "忽略空行(B)"},
    ("IDD_PRINTSETTING", "段数 (C)"): {"en": "Columns"},
    ("IDD_PRINTSETTING", "改行ぶら下げ"): {"zh": "换行符悬挂"},
    ("IDD_PRINTSETTING", "句読点ぶら下げ"): {"zh": "标点悬挂"},
    ("IDD_PRINTSETTING", "縦方向の行数："): {"en": "Lines per page :", "zh": "每页行数:"},
    ("IDD_PROP_SCREEN", "改行ぶら下げ(^)"): {"zh": "换行符悬挂(^)"},
    ("IDD_PROP_SCREEN", "句読点ぶら下げ(\\)"): {"zh": "标点悬挂(\\)"},
    ("IDD_PROP_SCREEN", "ぶら下げを隠す(-)"): {"en": "Hide the hanging part(-)", "zh": "隐藏悬挂的部分(-)"},
    ("IDD_PROP_SCREEN", "禁則処理"): {"en": "Line Breaking Rules"},
    ("IDD_PROP_COLOR", "ブロック型(F)"): {"zh": "块注释1(F)"},
    ("IDD_PROP_COLOR", "ブロック型(A)"): {"zh": "块注释2(A)"},
    ("IDD_PROP_COLOR", "行型(M)"): {"zh": "行注释1(M)"},
    ("IDD_PROP_COLOR", "行型(E)"): {"zh": "行注释2(E)"},
    ("IDD_PROP_COLOR", "行型(G)"): {"zh": "行注释3(G)"},
    ("IDD_PROP_WINDOW", "折り返し単位(R)"): {"zh": "折行单位(R)"},
    ("IDD_PROP_WINDOW", "改行単位(W)"): {"zh": "换行单位(W)"},
}
used_fixes = set()


def add_keys(source, dialog, items):
    """IDC_STATIC 的标签在 App 里按文字找（PropPage.label、setEnabled）：英文、中文的加上日文的文字 "key"。
    控件的顺序与日文相同（ID 的顺序在 LocalizationTests 里确认）。原版の訳が間違っている所はここで直す（TEXT_FIXES）"""
    if source == "sakura_core/sakura_rc.rc":
        return items
    _, ja_items = controls(read_rc(), dialog)
    for c, j in zip(items, ja_items):
        fix = TEXT_FIXES.get((dialog, j.get("text")), {})
        if fix:
            used_fixes.add((dialog, j["text"]))
        if SOURCE_LANG[source] in fix:
            c["text"] = fix[SOURCE_LANG[source]]
        if c["id"] == "IDC_STATIC" and j["id"] == "IDC_STATIC" and j.get("text") and j.get("text") != c.get("text"):
            c["key"] = j["text"]
    return items


def fill_missing(source, dialog, items):
    """日文的模板有、语言包没有的控件补上（位置照日文）。没有准备文字时报错"""
    global JA_LINES
    if source == "sakura_core/sakura_rc.rc":
        return items
    if JA_LINES is None:
        JA_LINES = read_rc()
    _, ja_items = controls(JA_LINES, dialog)
    have = {(c["id"], c["kind"]) for c in items}
    result = list(items)
    for n, c in enumerate(ja_items):
        if (c["id"], c["kind"]) in have:
            continue
        key = (dialog, c["id"])
        texts = MISSING_CONTROL_TEXT.get(source, {})
        if key not in texts:
            raise SystemExit(f"{source}: {dialog} に {c['id']} がない（MISSING_CONTROL_TEXT に文字を追加すること）")
        copy = dict(c)
        copy["text"] = texts[key]
        result.insert(min(n, len(result)), copy)
    return result


def strings(lines):
    """STRINGTABLE 的字符串（名字 → 显示的文字）"""
    result = {}
    inside = False
    for line in lines:
        if line.strip() == "STRINGTABLE":
            inside = True
            continue
        if inside and line.strip() == "END":
            inside = False
            continue
        if inside:
            m = re.match(r'^\s*(\w+)\s*,?\s*"((?:[^"]|"")*)"', line)
            if m:
                result[m.group(1)] = text_of(m.group(2))
    return result


def write(lines, pages_def, dialog_names, out, source="sakura_core/sakura_rc.rc"):
    table = strings(lines)
    table.update({k: v for k, v in SUPPLEMENT.get(SOURCE_LANG.get(source, "ja"), {}).items() if k in table})
    pages = []
    for name, dialog, _ in pages_def:
        size, items = controls(lines, dialog, SOURCE_LANG.get(source, "ja"))
        items = add_mac_controls(source, dialog, add_keys(source, dialog, fill_missing(source, dialog, items)))
        title = table.get(PAGE_TITLES.get(dialog, ""), name)
        pages.append({"name": name, "title": title, "dialog": dialog, "size": size, "controls": items})
    dialogs = []
    for dialog in dialog_names:
        size, items = controls(lines, dialog, SOURCE_LANG.get(source, "ja"))
        items = add_keys(source, dialog, fill_missing(source, dialog, items))
        dialogs.append({"name": caption(lines, dialog), "dialog": dialog, "size": size, "controls": items})
    out_lines = ['{"source": "' + source + '", "pages": [']
    out_lines += dump(pages)
    out_lines.append('], "dialogs": [')
    out_lines += dump(dialogs)
    out_lines.append("]}")
    data = "\n".join(out_lines)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(data + "\n")


def main():
    base_dir = sys.argv[1] if len(sys.argv) > 1 else RESOURCES
    for source, sub in LANGUAGES:
        with open(os.path.join(ROOT, source), "rb") as f:
            lines = f.read().decode("utf-16").splitlines()
        out_dir = os.path.join(base_dir, sub) if sub else base_dir
        write(lines, PAGES, DIALOGS, os.path.join(out_dir, "CommonSettingsDialogs.json"), source)
        write(lines, TYPE_PAGES, TYPE_DIALOGS, os.path.join(out_dir, "TypeSettingsDialogs.json"), source)
        write(lines, [], OUTLINE_DIALOGS, os.path.join(out_dir, "OutlineDialogs.json"), source)
        write(lines, [], GREP_DIALOGS, os.path.join(out_dir, "GrepDialogs.json"), source)
        write(lines, [], EDIT_SUPPORT_DIALOGS, os.path.join(out_dir, "EditSupportDialogs.json"), source)
        write(lines, [], FILE_SAFETY_DIALOGS, os.path.join(out_dir, "FileSafetyDialogs.json"), source)
        write(lines, [], PRINT_DIALOGS, os.path.join(out_dir, "PrintDialogs.json"), source)
    left = set(TEXT_FIXES) - used_fixes
    if left:
        raise SystemExit(f"TEXT_FIXES の日文が見つからない: {sorted(left)}")


if __name__ == "__main__":
    main()
