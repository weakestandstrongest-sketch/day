import sys,json,torch,itertools;from lm import LM
d=sys.argv[1];g=json.load(open(d+'/g.json'));q=json.load(open(d+'/q.json'));T=[x['ctx'][-60:]+g[x['id']]['ans'][0] for x in q if len(x['ctx'])>40][::10];T=[t[:60] for t in T if len(t)>=60];print('PROBE n',len(T))
r=[]
with torch.no_grad():
    for off in (0,5,1,2,3,4):
        m=LM(d,off)
        for th,half,sc,eps in itertools.product((1e4,1e5),(0,1),(1.,512**.5),(1e-6,)):
            m.set(th,half,sc,eps)
            for b in (0,1,2,3,4,None,7454,7455,7456,7457,7458) if sc==1 and th==1e4 else (0,None):
                u=1;ids=torch.tensor([([] if b is None else [b])+[m.voc.get(c,u) for c in t] for t in T]);l=m(ids).log_softmax(-1);p=l[:,:-1].gather(-1,ids[:,1:,None])[...,0];r.append((-p.mean().item(),-p[:,0].mean().item(),off,th,half,sc,b))
for x in sorted(r)[:14]: print('PROBE',x)
