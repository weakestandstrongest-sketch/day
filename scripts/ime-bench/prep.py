import json,sys
o,aj,mk=sys.argv[1:4];q=[];g={}
def hira(s): return ''.join(chr(ord(c)-96) if 'ァ'<=c<='ヶ' else c for c in s)
for i,x in enumerate(json.load(open(aj))): k='A%d'%i; q.append(dict(id=k,ctx=x['context_text'],kana=hira(x['input']))); g[k]=dict(ans=x['expected_output'],set=k)
for l in open(mk):
    x=json.loads(l); k=x['id']; q.append(dict(id=k,ctx=x['context'],kana=x['reading'])); g[k]=dict(ans=x['answers'],set=x['set_id'])
json.dump(q,open(o+'/q.json','w'),ensure_ascii=False);json.dump(g,open(o+'/g.json','w'),ensure_ascii=False)
