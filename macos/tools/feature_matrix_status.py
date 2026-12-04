#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
# SPDX-License-Identifier: Zlib
"""第 50 步：核对功能对照表。

按 Mac 版的源码，给 macos/docs/feature-matrix.csv 的每一行填上「Mac 版」「Mac 版说明」两列：
    已移植  菜单・快捷键能执行（CommandTable.swift 的表、CursorCommands・ISearch 的表、ホイール、登録済みマクロ），
            或宏能执行（MacroHost.swift 的 commandsHandledHere・functionsHandledHere）
    不移植  沙盒下不可行，或已经决定不做（DECIDED，写明原因）
    未移植  还没有做
非命令功能的行按 NON_COMMAND（人工核对的结论）填。
App 的单元测试 FeatureMatrixTests 在运行时用真的 CommandTable・MacroHost 再核对一遍，表和代码不一致时失败。

用法：python3 macos/tools/feature_matrix_status.py          写回 CSV，打印汇总
      python3 macos/tools/feature_matrix_status.py --check  只检查，不一致时返回 1
"""
import collections
import csv
import io
import os
import re
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..', '..'))
CSV = os.path.join(ROOT, 'macos/docs/feature-matrix.csv')
SRC = os.path.join(ROOT, 'macos/app/Sources')

DONE, SKIP, TODO = '已移植', '不移植', '未移植'

# 已经决定不做的命令（沙盒下不可行的以外）
DECIDED = {
    'F_TAGJUMP_LIST': '原版也没有处理（HandleCommand 里没有）。タグジャンプ一覧由ダイレクトタグジャンプ等打开（第 44 步）',
    'F_TAGS_MAKE': '原版调用 ctags.exe（GPL），不附带（2026-11-26 项目负责人确认，第 44 步）',
    'F_EXTHELP1': 'Windows 的外部帮助（.chm・.hlp）。Mac 版的帮助是内置的 HTML（第 49 步的偏离项）',
}

# 非命令功能（按功能的写法找行）：(状态, 说明)
NON_COMMAND = {
    '字符编码自动识别': (DONE, '第 16～19 步。编码转换与 Windows 逐字节对照'),
    '打开/保存时保持 BOM': (DONE, '第 30 步'),
    '最近打开的文件和文件夹': (DONE, '第 31 步。用安全书签保存访问权限'),
    '自动保存': (DONE, '第 46 步'),
    '保存时备份': (DONE, '第 46 步'),
    '外部修改后自动重新载入': (DONE, '第 46 步'),
    '文件独占锁': (SKIP, 'Mac 版不锁文件（第 46 步：「排他制御」不起作用）'),
    '语法高亮与文件类型设置': (DONE, '第 33、40 步'),
    '行号、折返': (DONE, '第 27、28 步。绘制用 Core Text'),
    '工具栏、状态栏、标签栏、缩略图': (DONE, '工具栏・状态栏・标签栏第 38 步；缩略图（ミニマップ）第 60 步'),
    '日、英、中三种界面语言': (DONE, '第 48 步。跟随系统的语言'),
    '多进程 + 共享内存': (DONE, '改为单进程多窗口（第 26 步）'),
    '任务托盘常驻进程': (SKIP, 'Mac 没有任务托盘；单进程，不需要常驻进程'),
    '命令行参数': (DONE, '第 63 步。-X・-Y・-CODE 等全部的参数，启动时有效（open --args）。-GROUP 启动时没有窗口不起作用'),
    'sakura.ini 读写与导入': (DONE, '第 21、35 步。格式与原版兼容'),
    '键位设置的导入导出': (DONE, '第 41 步。*.key・*.ini・*.mnu 与原版相同'),
    '键盘宏': (DONE, '第 45 步'),
    'JScript 宏': (DONE, '第 45 步（JavaScriptCore）'),
    'VBScript 宏': (SKIP, '依赖 Windows 脚本宿主'),
    'PPA 宏': (SKIP, '依赖 Windows 专有 DLL'),
    'Python 宏': (SKIP, '项目负责人决定不做'),
    '插件（DLL / WSH 插件）': (SKIP, 'DLL・WSH 在沙盒里不能用'),
    '正则表达式（bregonig.dll）': (DONE, '第 20 步。Onigmo 静态链接'),
    'Migemo 罗马字搜索': (DONE, '第 44 步。引擎内置，词典（GPL）不附带，用户指定'),
    '关键字帮助、补全词典': (DONE, '第 44 步'),
    'HTML 帮助（CHM）': (DONE, '第 49 步。内置 HTML 帮助'),
}


def code_set(path, name, codes):
    s = open(path, encoding='utf-8').read()
    i = s.index(name)
    j = s.index('\n    ]', i)
    body = s[i:j]
    out = {int(x) for x in re.findall(r'\b(\d{5})\b', body)}
    out |= {codes[n] for n in re.findall(r'Code\.(\w+)', body)}
    return out


def implemented():
    table = os.path.join(SRC, 'CommandTable.swift')
    s = open(table, encoding='utf-8').read()
    i = s.index('static let selectors')
    j = s.index('\n    ]', i)
    menu = {int(x) for x in re.findall(r'^\s*(\d{5}):', s[i:j], re.M)}
    s2 = open(os.path.join(SRC, 'CursorCommands.swift'), encoding='utf-8').read()
    i = s2.index('static let cursorCommands')
    menu |= {int(x) for x in re.findall(r'\b(\d{5}):', s2[i:s2.index('\n    ]', i)])}
    s3 = open(os.path.join(SRC, 'ISearch.swift'), encoding='utf-8').read()
    i = s3.index('static let isearchCommands')
    menu |= {int(x) for x in re.findall(r'\b(\d{5}):', s3[i:s3.index('\n    ]', i)])}
    menu |= set(range(30385, 30393))		# ホイール（CommandTable.selector(for:)）
    menu |= set(range(31501, 31525)) | {31580}	# 右クリックメニュー・カスタムメニュー（CommandTable.selector(for:)。第 62 步）
    host = os.path.join(SRC, 'MacroHost.swift')
    h = open(host, encoding='utf-8').read()
    codes = {n: int(v) for n, v in re.findall(r'(\w+) = (\d{5})', h[h.index('enum Code'):h.index('commandsHandledHere')])}
    macro = code_set(host, 'static let commandsHandledHere', codes) | code_set(host, 'static let functionsHandledHere', codes)
    return menu, macro


def status(row, menu, macro):
    if row['种类'] != '命令':
        for key, value in NON_COMMAND.items():
            if key in row['中文名']:
                return value
        raise SystemExit(f'没有核对结论的非命令功能：{row["中文名"]}')
    code = int(row['编号'])
    if code in menu and code in macro:
        return DONE, '菜单・快捷键・宏'
    if code in menu:
        return DONE, '菜单・快捷键'
    if code in macro:
        return DONE, '宏'
    if row['分类'] == '沙盒下不可行':
        return SKIP, row['说明'] or '沙盒下不可行'
    if row['命令名'] in DECIDED:
        return SKIP, DECIDED[row['命令名']]
    return TODO, ''


def main(argv):
    check = '--check' in argv
    with open(CSV, encoding='utf-8-sig', newline='') as f:
        reader = csv.DictReader(f)
        fields = [x for x in reader.fieldnames if x not in ('Mac 版', 'Mac 版说明')]
        rows = list(reader)
    menu, macro = implemented()
    out = io.StringIO()
    writer = csv.DictWriter(out, fieldnames=fields + ['Mac 版', 'Mac 版说明'], lineterminator='\n')
    writer.writeheader()
    counts = collections.Counter()
    for row in rows:
        row['Mac 版'], row['Mac 版说明'] = status(row, menu, macro)
        counts[(row['种类'], row['分组'], row['Mac 版'])] += 1
        counts[('合计', row['Mac 版'])] += 1
        counts[('优先级', row['优先级'], row['Mac 版'])] += 1
        writer.writerow(row)
    text = '﻿' + out.getvalue()
    old = open(CSV, encoding='utf-8', newline='').read()
    if check:
        if old != text:
            print('feature-matrix.csv 的「Mac 版」列与源码不一致：运行 python3 macos/tools/feature_matrix_status.py')
            return 1
        print('feature-matrix.csv 与源码一致')
        return 0
    with open(CSV, 'w', encoding='utf-8', newline='') as f:
        f.write(text)
    for k, v in sorted(counts.items()):
        print(*k, v, sep='\t')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
