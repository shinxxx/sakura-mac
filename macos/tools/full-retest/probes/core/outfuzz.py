#!/usr/bin/env python3
"""outfuzz の文書（compare-more/make_more.py の部品を崩したもの）を作って動かす。使い方: core.sh run outfuzz.py <asan|rel> <種> <数> [飛ばす種類,…]"""
import os, random, re, struct, subprocess, sys
S = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../compare-more/make_more.py'); src = open(S, encoding='utf-8').read(); g = {}
a = src.index('# ---- アウトライン解析'); exec('import random\n' + src[a:src.index('here = ')], g); F = g['F']
kind, seed, n = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]); skip = sys.argv[4] if len(sys.argv) > 4 else ''
r = random.Random(seed * 7919); docs = []
FRAG = ['<', '>', '</', '/>', '<!--', '-->', '"', "'", '{', '}', '(', ')', ';', ':', '::', '/*', '*/', '//', '\\', '#', '=', ',', '.', '　', '\t', ' ', '\\\r\n', 'R"(', ')"', '@', '%', '&', '[', ']', '|', '~', '\x00', '𠮷', 'あ', '\x85', '\u2028', 'p', 'h1', 'li', 'class', 'operator', 'template', 'end', 'sub', 'def', '\r', '\n']
def doc():
    k = int(os.environ['OUTFUZZ_KIND']) if 'OUTFUZZ_KIND' in os.environ else r.choice(list(F)); mix = r.random(); L = []
    for _ in range(r.choice([1, 2, 3, 5, 8, 16, 30])):
        x = r.choice(F[k if r.random() < 0.9 else r.choice(list(F))])
        for _ in range(r.choice([0, 0, 0, 1, 1, 2, 4])):
            i = r.randint(0, len(x)); q = r.random()
            if q < 0.4: x = x[:i] + r.choice(FRAG) + x[i:]
            elif q < 0.6: j = min(len(x), i + r.randint(1, 4)); x = x[:i] + x[j:]
            elif q < 0.8: x = x + r.choice([' ', '', '\t']) + r.choice(F[k])
            else: x = x[:i]
        L.append(x)
    return r.choice(['\r\n', '\r\n', '\n']).join(L) + r.choice(['', '\r\n'])
docs = [doc() for _ in range(n)]; W = 'work/of-%s-%d' % (kind, seed); os.makedirs(W, exist_ok=True); f = W + '/docs.bin'
with open(f, 'wb') as o:
    for d in docs: b = d.encode('utf-16-le', 'surrogatepass'); o.write(struct.pack('<i', len(b) // 2) + b)
i = 0; env = dict(os.environ, OUTFUZZ_LOG=W + '/at.txt'); bad = {}
if kind == 'asan': env['ASAN_OPTIONS'] = 'detect_leaks=0:halt_on_error=1'
while i < n:
    p = subprocess.run(['./outfuzz-' + kind, W, f, str(i), skip], env=env, capture_output=True, text=True, errors='replace'); t = p.stdout + p.stderr
    for l in p.stdout.split('\n'):
        if l.startswith('NG 例外') : print(l)
    if p.returncode == 0: print(p.stdout.strip().split('\n')[-1]); break
    at, ty = map(int, open(W + '/at.txt').read().split()); e = re.search(r'ERROR: AddressSanitizer: (.*?) on|NG 落ちた.*', t); fr = [m for m in re.findall(r' in (\S+?)[(<].*? (\w+\.(?:cpp|h|hpp):\d+)', t) if 'std::' not in m[0]][:3]
    key = (ty, fr[0] if fr else (e[0][:80] if e else str(p.returncode))); bad.setdefault(key, []).append(at)
    if len(bad[key]) == 1: print('NG 種類', ty, '文書', at, e[0][:120] if e else p.returncode, fr); print('   ', repr(docs[at])[:400])
    i = at + 1
for k, v in bad.items(): print(k, len(v), v[:5])
