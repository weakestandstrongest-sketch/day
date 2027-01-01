import json,sys,unicodedata,collections
d=sys.argv[1];g=json.load(open(d+'/g.json'));a={x['id']:x for x in json.load(open(d+'/a.json'))};q={x['id']:x for x in json.load(open(d+'/q.json'))}
N=lambda s:unicodedata.normalize('NFKC',s).replace('、','、')
def sc(name,f):
    for b in ('A','M'):
        ks=[k for k in g if (k[0]=='A' and k[1:].isdigit())==(b=='A')]; ok={k:f(k) for k in ks}; s=collections.defaultdict(list)
        for k in ks: s[g[k]['set']].append(ok[k])
        print(f"SCORE {name:12} {'AJIMEE' if b=='A' else 'MCK'} 文 {100*sum(ok.values())/len(ks):.1f} 大問 {100*sum(all(v) for v in s.values())/len(s):.1f} n={len(ks)}")
hit=lambda k,t:N(t) in {N(x) for x in g[k]['ans']}
if __name__=='__main__':
    sc('いま',lambda k:hit(k,a[k]['top']))
    sc('N-best 1位',lambda k:bool(a[k]['list']) and hit(k,a[k]['list'][0]))
    for n in (5,10,20,40,99): sc(f'{n}位まで',lambda k:any(hit(k,t) for t in a[k]['list'][:n]))
    import statistics as S;print('SCORE 候補の数',S.median(len(x['list']) for x in a.values()),'ms',S.median(x['ms'] for x in a.values()))
    m=[k for k in g if not any(hit(k,t) for t in a[k]['list'])][:40]
    for k in m: print('MISS',q[k]['kana'],'|',g[k]['ans'][0],'|',a[k]['list'][:3])
