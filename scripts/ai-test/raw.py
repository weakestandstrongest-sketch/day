# kotozute が渡すのと同じ文字列（会話の型に手で入れたもの）で、訳だけが返るか。歌詞は、この試験のために書いたもの
import json,time,urllib.request
A=[('Japanese','오늘 밤은 별이 정말 잘 보이네요. 잠깐 걸을까요?'),('Japanese','Could we push dinner to eight? My train is running late.'),('Korean','明日の朝、駅で会いましょう。傘を忘れないでね。'),('English','お疲れさまです。例の件、今日中に返事をもらえると助かります。'),('Japanese','안녕'),('Japanese','lol no way, he actually said that??'),('Chinese','すみません、このバスは空港に行きますか？'),('Japanese','Bonjour, je voudrais deux croissants et un café, s\'il vous plaît.')]
K=['창밖에 눈이 내리면','네 목소리가 자꾸 떠올라','Hold me like the first night','멈춰버린 시계처럼','난 아직 여기 서 있어','Oh, baby, don\'t look back','다시 봄이 온다 해도','우린 그때와 다를 거야']
def ask(to,t,extra=''):
    p=f'<｜hy_begin▁of▁sentence｜><｜hy_User｜>Translate the following text into {to}. Note that you should only output the translated result without any additional explanation:\n\n{t}<｜hy_Assistant｜>' if not extra else f'<｜hy_begin▁of▁sentence｜><｜hy_User｜>{extra}\n\n{t}<｜hy_Assistant｜>'
    b=json.dumps(dict(prompt=p,n_predict=600,temperature=.3,top_k=40,top_p=.8,min_p=.05,repeat_penalty=1.08,repeat_last_n=64,seed=7,cache_prompt=False)).encode()
    s=time.time();r=json.load(urllib.request.urlopen(urllib.request.Request('http://127.0.0.1:8080/completion',b,{'Content-Type':'application/json'}),timeout=300))
    return r['content'],r.get('stop_type'),time.time()-s,r.get('tokens_predicted')
for to,t in A:
    c,s,d,n=ask(to,t);print('TEST RAW',to,'|',t,'→',json.dumps(c,ensure_ascii=False),s,n,f'{d:.1f}s',flush=True)
c,s,d,n=ask('Japanese','\n'.join(K));L=c.strip().split('\n');print('TEST SONG lines',len(K),len(L),s,f'{d:.1f}s')
for a,b in zip(K,L+['-']*9):print('TEST SONG',a,'→',b)
c,s,d,n=ask('Japanese','\n'.join(K),'Please translate the following song lyrics into Japanese. Translate line by line, keep exactly the same number of lines, and output only the translation. Make it natural and poetic Japanese:');L=c.strip().split('\n');print('TEST SONG2 lines',len(K),len(L),s,f'{d:.1f}s')
for a,b in zip(K,L+['-']*9):print('TEST SONG2',a,'→',b)
