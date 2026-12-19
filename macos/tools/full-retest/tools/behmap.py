import re,os,subprocess,sys,glob,collections
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '../../../..'))
D = os.environ.get('RETEST_DATA', os.path.expanduser('~/Library/Containers/com.hanagumo.texteditor.uitests.xctrunner/Data/SakuraMacUITest/r6'))
OUT = os.environ.get('RETEST_OUT', os.path.join(ROOT, 'macos/app/build/test-results/full-retest'))
app = os.path.join(ROOT, 'macos/app')
# mapping id -> key
src=''.join(open(f,encoding='utf-8').read() for f in glob.glob(app+'/Sources/*.swift'))
idkey={}
for m in re.finditer(r'idc\("([A-Za-z0-9_]+)"\)\s*,\s*("([^"]+)"|([A-Za-z0-9_.]+))',src):
    idkey['IDC_'+m.group(1)]=m.group(3) or m.group(4)
# test corpus
corpus={}
for f in glob.glob(app+'/Tests/*.swift')+[os.path.join(ROOT,'macos/tools/full-retest/src/harness6.swift')]+glob.glob(app+'/../core/tests/*.cpp'):
    corpus[os.path.relpath(f,app)]=open(f,encoding='utf-8',errors='ignore').read()
corpus['UITests/SakuraMacUITests.swift(HEAD)']=subprocess.run(['git','-C',app,'show','HEAD:macos/app/UITests/SakuraMacUITests.swift'],capture_output=True,text=True).stdout
def find(tok):
    if not tok or len(tok)<4: return []
    pat=re.compile(r'(?<![A-Za-z0-9_])'+re.escape(tok)+r'(?![A-Za-z0-9_])')
    res=[]
    for f,t in corpus.items():
        for m in pat.finditer(t):
            # nearest preceding func test name
            pre=t[:m.start()]
            fn=re.findall(r'func (test[A-Za-z0-9_]+)|TEST\(\s*([A-Za-z0-9_]+)\s*,\s*([A-Za-z0-9_]+)',pre)
            name=''
            if fn:
                a=fn[-1]; name=a[0] or (a[1]+'.'+a[2])
            res.append(f.split('/')[-1]+':'+name)
    return sorted(set(res))
out=[]
for area in ['settings-common','settings-common-2','settings-type','settings-type-2']:
    p=f'{D}/{area}.tsv'
    if not os.path.exists(p): continue
    seen=set()
    for l in open(p,encoding='utf-8'):
        c=l.rstrip('\n').split('\t')
        if len(c)<3 or c[1] not in ('check','radio','popup','text','combo'): continue
        k=(c[0],c[2])
        if k in seen: continue
        seen.add(k)
        cid=c[2]; key=idkey.get(cid,'')
        hits=find(cid)+find(cid.replace('IDC_',''))+find(key.split('.')[-1] if key else '')
        hits=sorted(set(hits))
        out.append('\t'.join([area,c[0],c[1],cid,key,str(len(hits)),' '.join(hits[:6])]))
os.makedirs(OUT, exist_ok=True); open(os.path.join(OUT, 'behmap.tsv'),'w').write('\n'.join(out)+'\n')
cnt=collections.Counter(('有' if o.split('\t')[5]!='0' else '无') for o in out)
print(len(out),cnt)
