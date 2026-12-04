import csv, re, glob, os, sys
fm = list(csv.DictReader(open('/home/user/sakura-mac/macos/docs/feature-matrix.csv', encoding='utf-8-sig')))
src = open('/home/user/sakura/sakura_core/macro/CSMacroMgr.cpp', encoding='utf-8', errors='replace').read()
f2m = dict(re.findall(r'\{(F_\w+),\s*L"(\w+)"', src))
js = ''.join(open(p, encoding='utf-8', errors='replace').read() for p in glob.glob('/home/user/sakura-mac/macos/app/Tests/MacroSamples/WindowsCompare*.js'))
used = set(re.findall(r'Editor\.(\w+)\s*\(', js)) | set(re.findall(r'"(\w+)"', js))
menu = open('/tmp/c64/win3/compare64-windows/menu-main.txt', encoding='utf-8', errors='replace').read()
ctx = ''.join(open(p, encoding='utf-8', errors='replace').read() for p in glob.glob('/tmp/c64/**/*context*', recursive=True) if os.path.isfile(p))
tb = open('/tmp/c64/win3/compare64-windows/toolbar.txt', encoding='utf-8', errors='replace').read()
dlg = set(n.split('.')[0].split('-')[0] for n in os.listdir('/tmp/c64/win3/compare64-windows/dialogs'))
rows = []
for r in fm:
    c = r['命令名']; n = r['编号']
    how = []
    m = f2m.get(c)
    if m and m in used: how.append('マクロ')
    if n and ('#' + n) in menu: how.append('メニュー')
    if n and re.search(r'\b' + n + r'\b', tb): how.append('ツールバー')
    if c in dlg: how.append('ダイアログ')
    rows.append((r['种类'], r['分组'], c, n, r['日文名（原版）'], r['Mac 版'], m or '', '・'.join(how)))
w = csv.writer(sys.stdout, delimiter='\t')
for x in rows: w.writerow(x)
