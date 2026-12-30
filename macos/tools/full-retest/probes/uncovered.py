#!/usr/bin/env python3
"""単体テストが 1 回も通らなかった関数を出す（bundle.sh make cov → bundle.sh run cov … のあと）。
使い方：uncovered.py [ソースのパスの一部＝macos/app/Sources] [短すぎる関数を省く行数＝1]　→ ファイルごとに「行 行数 関数」。最後に全体の割合。
      uncovered.py lines <ソースのパスの一部>　→ 動いた関数の中の、動かなかった行のかたまり
テストの束の中の macos/app/Sources（App と同じソース）・macos/bridge・macos/core・sakura_core を数える。UI テストだけが通る所は分からない。"""
import json, os, re, subprocess, sys, collections
here = os.path.dirname(os.path.abspath(__file__)); root = subprocess.check_output(['git', '-C', here, 'rev-parse', '--show-toplevel'], text=True).strip()
W = os.environ.get('PROBE_WORK', root + '/macos/app/build/probes'); raw = [W + '/cov/' + f for f in os.listdir(W + '/cov') if f.endswith('.profraw')]
data = W + '/cov/all.profdata'; binary = W + '/bundle-cov/Build/Products/Debug/SakuraMacTests.xctest/Contents/MacOS/SakuraMacTests'
if not os.path.exists(data) or any(os.path.getmtime(f) > os.path.getmtime(data) for f in raw): subprocess.check_call(['xcrun', 'llvm-profdata', 'merge', '-sparse', '-o', data, *raw])
args = sys.argv[1:]; lines = bool(args) and args[0] == 'lines'; args = args[1:] if lines else args; want = args[0] if args else 'macos/app/Sources'; short = int(args[1]) if len(args) > 1 else 1
cache = W + '/cov/all.json'
if not os.path.exists(cache) or os.path.getmtime(cache) < os.path.getmtime(data):
    with open(cache, 'w') as f: subprocess.check_call(['xcrun', 'llvm-cov', 'export', binary, '-instr-profile', data, '-skip-expansions'], stdout=f, stderr=subprocess.DEVNULL)
d = json.load(open(cache))['data'][0]
if lines:
    for f in d['files']:
        if want not in f['filename']: continue
        src = open(f['filename'], encoding='utf-8', errors='replace').read().split('\n'); dead = []; count = None; seg = sorted(f['segments']); k = 0
        for n in range(1, len(src) + 1):	# その行の始めで有効な数と、行の中で始まる区切りの数の大きいほう
            best = count
            while k < len(seg) and seg[k][0] == n:
                line, col, c, has, *_ = seg[k]; count = c if has else None; k += 1
                if count is not None: best = count if best is None else max(best, count)
            if best == 0 and src[n - 1].strip() not in ('', '}', '};', '})') and not src[n - 1].strip().startswith('//'): dead.append(n)
        print('■', f['filename'].replace(root + '/', ''), '動かない行', len(dead)); run = []
        for n in dead + [None]:
            if run and (n is None or n > run[-1] + 2): print('  %d〜%d ｜ %s' % (run[0], run[-1], src[run[0] - 1].strip()[:150])); run = []
            if n is not None: run.append(n)
    sys.exit()
names = {}; hit = collections.Counter()
for f in d['functions']:	# 同じ場所の関数（特殊化・コピー）はまとめる。どれか 1 つでも動けば動いた
    file = f['filenames'][0]
    if want not in file: continue
    r = f['regions'][0]; key = (file, r[0], r[1]); names.setdefault(key, (f['name'], r[2])); hit[key] += f['count']
nice = subprocess.run(['xcrun', 'swift-demangle', '-simplified', '-compact'], input='\n'.join(names[k][0].split(':')[-1] for k in names), capture_output=True, text=True).stdout.split('\n')
files = collections.OrderedDict()
for key, title in zip(names, nice): files.setdefault(key[0], []).append((key, title))
total = dead = 0
for file in sorted(files):
    out = []
    for key, title in sorted(files[file]):
        total += 1
        if hit[key]: continue
        dead += 1; size = names[key][1] - key[1] + 1
        if size >= short: out.append('  %d  %d 行  %s' % (key[1], size, re.sub(r'^\(extension in \w+\):', '', title)[:170]))
    if out: print('■ %s：%d / %d 個が動いていない' % (file.replace(root + '/', ''), len(out), len(files[file]))); print('\n'.join(out))
print('関数 %d、一度も動いていない %d（%.1f %%）' % (total, dead, 100.0 * dead / max(1, total)))
