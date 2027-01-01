import json,sys;d=sys.argv[1];import shutil
shutil.copy(d+'/a0.json',d+'/a.json')
import score;from score import sc,hit,q,g
for p,t in enumerate((0,1,2)):
    a={x['id']:x for x in json.load(open(f'{d}/a{p}.json'))}
    for k in list(g):
        if k not in a: del g[k]
    sc(f'新しい変換 budget={('9','.06','.1')[t]}',lambda k:hit(k,a[k]['top']))
    m=sorted(t for x in a.values() for t in x['ms']);print('SCORE 1打ち ms 中央',m[len(m)//2],'95%',m[len(m)*95//100],'最大',m[-1],len(m))
b=[k for k in g if not hit(k,a[k]['top'])];print('SCORE まちがい',len(b),'辞書の候補にも無い',sum(not a[k].get('first') for k in b))
n=0
for k in g:
    if k[0]!='A' and not hit(k,a[k]['top']) and n<30: n+=1;print('RANKMISS',q[k]['ctx'][-15:],'|',g[k]['ans'][0],'|',a[k]['top'],a[k]['segs'][-1],a[k]['first'])
