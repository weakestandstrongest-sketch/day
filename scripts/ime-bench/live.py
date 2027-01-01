import json,sys,torch;d=sys.argv[1]
l=[x for i in range(4) for x in json.load(open(f'{d}/a{i}.json'))];json.dump(l,open(d+'/a.json','w'))
from lm import LM;from score import sc,hit,a,q,g
sc('新しい変換',lambda k:hit(k,a[k]['top']))
m=sorted(t for x in l for t in x['ms']);print('SCORE 1打ち ms 中央',m[len(m)//2],'95%',m[len(m)*95//100],'99%',m[len(m)*99//100],'最大',m[-1])
M=LM(d,5,1e4,1,1.);torch.set_grad_enabled(False)
for x in l[:400:40]:
    t=q[x['id']]['ctx'][-20:]
    if t: i=torch.tensor([[2]+[M.voc.get(c,1) for c in t]]);p=M(i)[0,:-1].log_softmax(-1).gather(-1,i[0,1:,None]).sum().item()-8*sum(c not in M.voc for c in t);print('SCORE C',round(x['lm'],3),'py',round(p,3))
n=0
for k in g:
    if k[0]!='A' and not hit(k,a[k]['top']) and n<40: n+=1;print('RANKMISS',q[k]['ctx'][-15:],'|',g[k]['ans'][0],'|',a[k]['top'],a[k]['segs'][-1],a[k]['first'])
