#!/usr/bin/env python3
"""第 71 步：原版的提示文字（sakura_rc.rc 的 STRINGTABLE，STR_xxx）在 Mac 版里有没有用到（静态）。
原版的代码里用到、Mac 版（Swift・bridge・core/api，加上编进核心库的原版文件）一次也没用到的 STR_，
多半是 Mac 版没有出的确认・警告・状态文字，打印成 TSV（STR 名, 编号, 日文, 原版用到的文件）。"""
import os, re, sys, glob, collections
sys.path.insert(0, os.path.dirname(__file__))
from settings_usage import ROOT, CORE, read, strip_comments, mac_own, dirs, excl, cm

ids = {}
for line in open(os.path.join(ROOT, "src", "main", "resources", "sakura_rc.h"), encoding='utf-8-sig', errors='replace'):
    m = re.match(r'#define\s+(STR_\w+)\s+(\d+)', line)
    if m:
        ids[m.group(1)] = int(m.group(2))
rc = read(os.path.join(CORE, 'sakura_rc.rc'))
text = {}
for m in re.finditer(r'^\s*(STR_\w+)\s+"((?:[^"]|"")*)"', rc, re.M):
    text[m.group(1)] = m.group(2).replace('""', '"')
EXCL = re.compile(r'(prop[\\/]|typeprop[\\/]|plugin[\\/]|macro[\\/]CPython|CPPA|CWSH|_os[\\/]|extmodule[\\/]CHtmlHelp|dlg[\\/]CDlgExec|CControlTray|CDlgPluginOption|CDlgCtrlCode)')
win = {p: strip_comments(read(p)) for p in glob.glob(os.path.join(CORE, '**', '*.cpp'), recursive=True) if not EXCL.search(os.path.relpath(p, CORE))}
mac_up = []
for d in dirs:
    mac_up += [p for p in glob.glob(os.path.join(CORE, d, '*.cpp')) if os.path.relpath(p, CORE).replace('\\', '/') not in excl]
mac_up += [os.path.join(ROOT, p) for p in re.findall(r'^\s+(sakura_core/\S+\.cpp)', cm, re.M)]
mac = {p: strip_comments(read(p)) for p in set(mac_up) | set(mac_own)}
mac_all = '\n'.join(mac.values())
# Swift は L10n.tr("…", comment: "STR_xxx") か lsf(数字) で使う。コメントの中の STR_ も数える（strip しない本文）
mac_raw = '\n'.join(read(p) for p in mac_own)
rows = []
for name, num in ids.items():
    users = collections.Counter()
    pat = re.compile(r'\b' + name + r'\b')
    for p, t in win.items():
        n = len(pat.findall(t))
        if n:
            users[os.path.relpath(p, CORE)] += n
    if not users:
        continue
    if pat.search(mac_all) or pat.search(mac_raw) or re.search(r'\b%d\b' % num, mac_raw):
        continue
    rows.append((name, str(num), text.get(name, ''), ', '.join('%s(%d)' % kv for kv in users.most_common(3))))
out = open(sys.argv[1], 'w', encoding='utf-8') if len(sys.argv) > 1 else sys.stdout
out.write('str\tid\ttext\twindows_uses\n')
for r in rows:
    out.write('\t'.join(r) + '\n')
print('%d strings, %d not used on Mac' % (len(ids), len(rows)), file=sys.stderr)
