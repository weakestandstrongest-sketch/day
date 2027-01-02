import json,sys,unicodedata,collections
d=sys.argv[1];g=json.load(open(d+'/g.json'));N=lambda s:unicodedata.normalize('NFKC',s)
for p,t in enumerate(('覚えなし','覚えあり・いま','区切りでは数えない','長い語だけ数える')):
    a={x['id']:x['top'] for x in json.load(open(f'{d}/a{p}.json'))}
    for b in 'AM':
        k=[x for x in a if (x[0]=='A' and x[1:].isdigit())==(b=='A')]; print('SCORE',t,'AJIMEE' if b=='A' else 'MCK',round(100*sum(N(a[x]) in {N(y) for y in g[x]['ans']} for x in k)/len(k),1),len(k))
