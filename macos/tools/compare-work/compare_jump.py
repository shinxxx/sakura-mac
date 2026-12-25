#!/usr/bin/env python3
"""タグジャンプ（J）の結果を比べる：飛んだ先と、戻ったときに元の所か。使い方: compare_jump.py <windows の macros/> <mac の macros/> [違いを出す数] [原版が落ちたものを出す数]"""
import re,sys,os,collections
def load(p):
    d={}
    for l in open(p,encoding='utf-8-sig').read().split('\n'):
        l=l.rstrip('\r'); m=re.match(r'([jt]\d+\.\d+)=(.*)$',l)
        if m: d[m[1]]=m[2]
    return d
def out(v):
    m=re.search(r' -> (\d+:\d+) → (\S+)(?: → (\S+)| -> error)?',v)
    if not m: return v[-30:],None
    a,b,c=m[1],m[2],m[3]
    return ('不动' if a==b else b), ('回到原处' if c==a else str(c))
W,M=sys.argv[1],sys.argv[2]; n=same=crash=0; bad=[]; kinds=collections.Counter(); cr=[]
macros=lambda d: {f for f in os.listdir(d) if f.startswith('WindowsCompareJ_')}
for f in sorted(macros(W)|macros(M)):
    if not all(os.path.exists(f'{d}/{f}/{f}.txt') for d in (W,M)): bad.append((f,'結果のファイルがない','','')); continue
    w=load(f'{W}/{f}/{f}.txt'); m=load(f'{M}/{f}/{f}.txt')
    for k in list(w)+[k for k in m if k not in w]:
        if k not in w: bad.append((k,'原版没有','',m[k])); continue
        if k not in m: bad.append((k,out(w[k]),'Mac 版没有','')); continue
        if 'CRASH' in w[k][:8]: crash+=1; cr.append((k,m[k])); continue
        n+=1; a,b=out(w[k]),out(m[k])
        if a==b: same+=1
        else: bad.append((k,a,b,m[k]))
print('比较',n,'一样',same,'不同',len(bad),'原版自己关掉',crash)
for b in bad[:int(sys.argv[3]) if len(sys.argv)>3 else 60]: print(b[0],'Win',b[1],'| Mac',b[2],'|',b[3][:230])
print('--- 原版关掉的'); 
for k,v in cr[:int(sys.argv[4]) if len(sys.argv)>4 else 30]: print(k,v[:230])
