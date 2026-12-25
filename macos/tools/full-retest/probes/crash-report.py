"""落ちた記録（~/Library/Logs/DiagnosticReports/*.ips）を、同じ落ち方ごとにまとめて表示する。使い方: python3 crash-report.py <名前の始め> [新しい方から何件] [何段]"""
import json,sys,glob,os
fs=sorted(glob.glob(os.path.expanduser('~/Library/Logs/DiagnosticReports/'+sys.argv[1]+'*.ips')),key=os.path.getmtime)[-int(sys.argv[2]) if len(sys.argv)>2 else -20:]
seen={}
for f in fs:
    t=open(f,encoding='utf-8',errors='replace').read(); b=json.loads(t.split('\n',1)[1])
    th=b['threads'][b['faultingThread']]; im=b['usedImages']
    fr=[(im[x['imageIndex']].get('name','?'),x.get('symbol','?'),x.get('symbolLocation',0)) for x in th['frames']]
    key=tuple(s for n,s,o in fr if n not in('libsystem_kernel.dylib','libsystem_pthread.dylib','libsystem_c.dylib'))[:6]
    seen.setdefault(key,[]).append(os.path.basename(f))
    if len(seen[key])==1:
        print('==',os.path.basename(f),b.get('exception',{}).get('type'),b.get('exception',{}).get('subtype','')[:80],len(fr),'frames')
        for n,s,o in fr[:int(sys.argv[3]) if len(sys.argv)>3 else 16]: print('   ',n[:22],s[:120],o)
for k,v in seen.items(): print(len(v),v)
