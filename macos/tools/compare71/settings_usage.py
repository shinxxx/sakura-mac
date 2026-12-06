#!/usr/bin/env python3
"""第 71 步：设定项在 Mac 版里有没有被用到（静态）。
CommonSetting*（env/CommonSetting.h）・STypeConfig（types/CType.h）的每个成员，数它在
  Windows 原版的「动作代码」（sakura_core 里，除去 ini 读写・设定对话框・默认值）里出现几次，
  Mac 版（macos/app/Sources・bridge・core/api・core/src，加上编进核心库的原版文件）里出现几次。
Windows 用到而 Mac 一次都没用到的，就是「设了也没反应」的候选，打印成 TSV（成员, ini 键, 结构, Windows 的文件）。
Mac 的 Swift 代码多半用 ini 键名（"bAutoIndent" 这样的字符串）读设定，所以 ini 键名在 Swift 里出现也算用到（设定画面的对应表除外）。"""
import os, re, sys, glob, collections

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
CORE = os.path.join(ROOT, 'sakura_core')

def read(p):
    b = open(p, 'rb').read()
    if b[:2] in (b'\xff\xfe', b'\xfe\xff'):
        return b.decode('utf-16')
    return b.decode('utf-8-sig', 'replace')

def strip_comments(t):
    t = re.sub(r'/\*.*?\*/', '', t, flags=re.S)
    return re.sub(r'//[^\n]*', '', t)

# 设定的结构
STRUCT_FILES = [os.path.join(CORE, 'env', 'CommonSetting.h'), os.path.join(CORE, 'types', 'CType.h')]
members = collections.OrderedDict()
for f in STRUCT_FILES:
    t = strip_comments(read(f))
    for m in re.finditer(r'struct\s+(\w+)\s*\{(.*?)\n\};', t, re.S):
        sname, body = m.group(1), m.group(2)
        for mm in re.finditer(r'\b(m_\w+)\s*(?:\[[^\]]*\])*\s*;', body):
            members.setdefault(mm.group(1), sname)
        for mm in re.finditer(r'\b(m_\w+)\s*(?:\[[^\]]*\])*\s*,', body):
            members.setdefault(mm.group(1), sname)

# 读写函数（GetXxx() { return m_xxx; }・SetXxx）也算成员的使用
accessor = collections.defaultdict(list)
for f in STRUCT_FILES:
    t0 = strip_comments(read(f))
    for m in re.finditer(r'\b((?:Get|Set|Is)\w+)\s*\([^)]*\)\s*(?:const)?\s*\{([^{}]*)\}', t0):
        for mm in re.findall(r'\bm_\w+', m.group(2)):
            accessor[mm].append(m.group(1))

# ini 键名（ShareData_IO.cpp・CType 的读写）
inikey = {}
for f in glob.glob(os.path.join(CORE, 'env', 'CShareData_IO.cpp')) + glob.glob(os.path.join(CORE, 'env', '*IO*.cpp')):
    t = read(f)
    for m in re.finditer(r'(?:LTEXT\(|L)"(\w+)"\)?\s*,\s*([\w\.\->\[\]\(\) ]+)', t):
        ms = re.findall(r'\bm_\w+', m.group(2))
        if ms:
            inikey.setdefault(ms[-1], m.group(1))

# Windows 的动作代码：除去 ini 读写・设定对话框・默认值
EXCLUDE_WIN = re.compile(r'(env[\\/]CShareData|env[\\/]CDocTypeManager|prop[\\/]|typeprop[\\/]|dlg[\\/]CDlgWinSize|env[\\/]CommonSetting|types[\\/]CType\.|types[\\/]CType_|_IO|ShareData)')
win_files = [p for p in glob.glob(os.path.join(CORE, '**', '*.cpp'), recursive=True) + glob.glob(os.path.join(CORE, '**', '*.h'), recursive=True)
             if not EXCLUDE_WIN.search(os.path.relpath(p, CORE))]

# Mac：核心库里编进去的原版文件（CMakeLists）
cm = read(os.path.join(ROOT, 'macos', 'core', 'CMakeLists.txt'))
dirs = re.search(r'set\(SAKURA_CORE_DIRS ([^)]*)\)', cm).group(1).split()
excl = re.findall(r'^\s+(\S+\.cpp)', re.search(r'set\(SAKURA_CORE_EXCLUDE(.*?)\n\)', cm, re.S).group(1), re.M)
mac_up = []
for d in dirs:
    mac_up += [p for p in glob.glob(os.path.join(CORE, d, '*.cpp')) if os.path.relpath(p, CORE).replace('\\', '/') not in excl]
mac_up += [os.path.join(ROOT, p) for p in re.findall(r'^\s+(sakura_core/\S+\.cpp)', cm, re.M)]
mac_up = [p for p in mac_up if not EXCLUDE_WIN.search(os.path.relpath(p, CORE))]
mac_own = [p for p in glob.glob(os.path.join(ROOT, 'macos', 'app', 'Sources', '*.swift'))
           + glob.glob(os.path.join(ROOT, 'macos', 'bridge', '**', '*.*'), recursive=True)
           + glob.glob(os.path.join(ROOT, 'macos', 'core', 'api', '*.*'))
           + glob.glob(os.path.join(ROOT, 'macos', 'core', 'src', '*.*'))]
# 设定画面的对应表（ini 键和控件的表）：只出现在这里不算用到
SETTINGS_UI = re.compile(r'(CommonSettingsPages|TypeSettingsPages|TypeSettingsColor|TypeSettingsRegexKeyHelp|CommonSettingsWindow|TypeSettingsWindow|CustomMenuToolbarPages|KeyBindPage|KeywordSettingsPage|MainMenuPage|SettingsImport)\.swift$')

def texts(files):
    return {p: strip_comments(read(p)) for p in files}
W, MU, MO = texts(win_files), texts(mac_up), texts(mac_own)

def count(name, corpus, word=True):
    pat = re.compile(r'\b' + re.escape(name) + r'\b') if word else re.compile(re.escape(name))
    hits = collections.Counter()
    for p, t in corpus.items():
        n = len(pat.findall(t))
        if n:
            hits[os.path.relpath(p, ROOT)] += n
    return hits

def main():
    rows = []
    for m, s in members.items():
        w = count(m, W)
        mu = count(m, MU)
        mo = count(m, MO)
        for a in accessor.get(m, []):
            w.update(count(a, W)); mu.update(count(a, MU)); mo.update(count(a, MO))
        if not w:
            continue
        key = inikey.get(m, '')
        sw = collections.Counter()
        if key:
            k = count('"' + key + '"', {p: t for p, t in MO.items() if p.endswith('.swift') and not SETTINGS_UI.search(p)}, word=False)
            sw.update(k)
        if mu or mo or sw:
            continue
        rows.append((m, key, s, ', '.join('%s(%d)' % (os.path.relpath(os.path.join(ROOT, p), CORE) if p.startswith('sakura_core') else p, n) for p, n in w.most_common(4))))
    out = sys.argv[1] if len(sys.argv) > 1 else '-'
    f = open(out, 'w', encoding='utf-8') if out != '-' else sys.stdout
    f.write('member\tini\tstruct\twindows_uses\n')
    for r in rows:
        f.write('\t'.join(r) + '\n')
    print('%d members, %d candidates' % (len(members), len(rows)), file=sys.stderr)


if __name__ == '__main__':
    main()
