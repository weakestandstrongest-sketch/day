import sys,json,torch,time,collections;from lm import LM;from score import hit,sc,g,a,q
import score
torch.set_grad_enabled(False);m=LM(sys.argv[1],5,1e4,1,1.);BOS=2
def lp(ctx,cs):
    c=[BOS]+[m.voc.get(x,1) for x in ctx[-60:]];R=[c+[m.voc.get(x,1) for x in t] for t in cs];n=max(map(len,R));ids=torch.tensor([r+[0]*(n-len(r)) for r in R])
    l=m(ids)[:,len(c)-1:-1].log_softmax(-1);p=l.gather(-1,ids[:,len(c):,None])[...,0]
    return [(p[i,:len(t)].sum()-8*sum(x not in m.voc for x in t)).item() for i,t in enumerate(cs)]
def beam(k,W,O,al):
    # 区切りごとに、候補を前から足していく
    done={};x=a[k]
    for cut in x['cuts'][:4]:
        B=[('',0.)]
        for u in cut:
            N={}
            for t,c in B:
                for w,v in x['opts'][u][:O]:
                    v=float(v);v=-25. if v<-90 else v;N.setdefault(t+w,c+v)
            T=list(N);L=lp(q[k]['ctx'],T);B=[(t,N[t]) for _,t in sorted(zip([l+al*N[t] for l,t in zip(L,T)],T),reverse=True)[:W]]
        for t,c in B: done.setdefault(t,c)
    return done
A=[k for k in g if k[0]=='A' and k[1:].isdigit()];M=[k for k in g if k not in set(A)];F=int(sys.argv[2]);S=set(A[::2]);st=sorted({g[k]['set'] for k in M})[::4];S|={k for k in M if g[k]['set'] in set(st)}
for k in list(g):
    if k not in S: del g[k]
L={};t=time.time()
for k in g:
    l=a[k]['list'] or [a[k]['top']];L[k]=(l,lp(q[k]['ctx'],l),a[k]['cost'] or [0])
print('RANK ms/文',1000*(time.time()-t)/len(g))
sc('いま',lambda k:hit(k,a[k]['top']))
for al in (0,.1,.2,.3,.5,.8,1.2): sc(f'並べ直し a={al}',lambda k:hit(k,max(zip(*L[k]),key=lambda x:x[1]+al*x[2])[0]))
L0={k:lp('',L[k][0]) for k in g};sc('文脈なし a=.3',lambda k:hit(k,max(zip(L[k][0],L0[k],L[k][2]),key=lambda x:x[1]+.3*x[2])[0]))
for W,O in ((6,8),):
    D={};t=time.time()
    for k in g: D[k]=beam(k,W,O,.3)
    print('RANK beam',W,O,'ms/文',1000*(time.time()-t)/len(g));R={k:dict(zip(D[k],lp(q[k]['ctx'],list(D[k])))) if D[k] else {a[k]['top']:0} for k in g}
    sc('beam 上限',lambda k:any(hit(k,t) for t in R[k]))
    for al in (0,.1,.2,.3,.5): sc(f'beam a={al}',lambda k:hit(k,max(R[k],key=lambda t:R[k][t]+al*D[k].get(t,0))))
n=0
for k in g:
    b=max(R[k],key=lambda t:R[k][t]+.2*D[k].get(t,0))
    if not hit(k,b) and n<30: n+=1;print('RANKMISS',q[k]['ctx'][-15:],'|',g[k]['ans'][0],'|',b)
