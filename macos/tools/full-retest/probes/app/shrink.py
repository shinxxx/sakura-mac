"""macrofuzz が落ちたときのマクロを、落ちるままできるだけ短くする。
使い方: MF_KEEP=<フォルダー> host.sh run macrofuzz <種> <数> で残したフォルダーを渡す: python3 shrink.py <フォルダー>　→ <フォルダー>-min.json"""
import json,os,subprocess,sys,glob,re,time,base64,tempfile
HOST=os.path.join(os.path.dirname(os.path.abspath(__file__)),'../host.sh'); keep=os.path.abspath(sys.argv[1]); WORK=tempfile.mkdtemp(prefix='shrink-')+'/'
def run(ses,name='shr.json',verbose=False):
    json.dump(ses,open(WORK+name,'w'),ensure_ascii=False)
    r=subprocess.run([HOST,'run','macrofuzz','replay',WORK+name]+(['v'] if verbose else []),stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=200)
    return r.returncode,r.stdout.decode('utf-8','replace')
ses=[]
for p in sorted(glob.glob(keep+'/*.js')):
    m=int(os.path.basename(p)[:4])
    if m%25==0: ses.append({'f0':base64.b64encode(open(f'{keep}/f0-{m}','rb').read()).decode(),'macros':[],'phase':(-m)%4})
    t=open(p,encoding='utf-8').read(); t=re.sub(r'/var/folders/[^\']*?macrofuzz-\d+','%DIR%',t); out=[]
    for l in [l for l in t.split('\n') if l]:
        l=re.sub(r"^T = Date\.now\(\); ",'',l); l=re.sub(r" T = Date\.now\(\) - T; if \(T > 700\).*$",'',l)
        if l.startswith('if (SLOW'): continue
        out.append(l)
    ses[-1]['macros'].append(out)
print(len(ses),'文書',sum(len(s['macros']) for s in ses),'マクロ',sum(len(m) for s in ses for m in s['macros']),'行',flush=True); t0=time.time()
rc,o=run(ses); print('全部',rc,o[-120:],f'{time.time()-t0:.0f} 秒',flush=True)
if rc==0: sys.exit()
bad=rc
def ddmin(items,test):
    n=2
    while len(items)>=2:
        k=max(1,len(items)//n); done=False
        for i in range(0,len(items),k):
            c=items[:i]+items[i+k:]
            if c and test(c): items=c; n=max(n-1,2); done=True; break
        if not done:
            if k==1: break
            n=min(len(items),n*2)
    return items
def save(): json.dump(ses,open(f'{keep}-min.json','w'),ensure_ascii=False,indent=1)
ses=ddmin(ses,lambda c: run(c)[0]==bad); save(); print('文書',len(ses),f'{time.time()-t0:.0f} 秒',flush=True)
def back(c):   # (文書番号, マクロ番号, 行) → もとの形
    out=[]; ls=None; lm=None
    for s,m,l in c:
        if s!=ls: out.append({'f0':ses[s]['f0'],'macros':[],'phase':ses[s]['phase']}); ls=s; lm=None
        if m!=lm: out[-1]['macros'].append([] if l.startswith('var E') else ["var E = Editor, n = 0, T = 0, SLOW = '';"]); lm=m
        out[-1]['macros'][-1].append(l)
    return out
ms=[(s,m) for s,x in enumerate(ses) for m in range(len(x['macros']))]
exp=lambda c:[(s,m,l) for s,m in c for l in ses[s]['macros'][m]]
ms=ddmin(ms,lambda c: run(back(exp(c)))[0]==bad); print('マクロ',len(ms),f'{time.time()-t0:.0f} 秒',flush=True)
flat=ddmin(exp(ms),lambda c: run(back(c))[0]==bad); ses2=back(flat); ses=ses2; save()
print('行',len(flat),f'{time.time()-t0:.0f} 秒',flush=True)
for s in ses:
    print('== f0',repr(base64.b64decode(s['f0'])[:160]))
    for m in s['macros']:
        print('--'); [print('  ',l[:230]) for l in m]
print(run(ses,'shr.json',True)[1][-700:])
