import json,sys,time,urllib.request as u
# 文はすべて、このテストのために書いたもの
Q=[("歌ふう1行ずつ","ko",["너의 이름을 부르면 밤하늘이 켜져","괜찮은 척했지만 사실은 보고 싶었어","발걸음이 자꾸 네 쪽으로 기울어","Baby don't let go, 이 순간을 놓치지 마","심장이 쿵, 멈출 수 없는 리듬"]),
("歌ふうまとめて","ko",["너의 이름을 부르면 밤하늘이 켜져\n괜찮은 척했지만 사실은 보고 싶었어\n발걸음이 자꾸 네 쪽으로 기울어\nBaby don't let go, 이 순간을 놓치지 마\n심장이 쿵, 멈출 수 없는 리듬"]),
("韓国語の会話","ko",["오늘 늦을 것 같으니까 먼저 먹고 있어. 도착하면 연락할게!","이 근처에 짐 맡길 수 있는 데 있어요?","품절된 상품은 다음 주 화요일에 다시 입고될 예정입니다."]),
("英語","en",["Slow-braised short rib with miso glaze, served over creamy polenta. Contains dairy. Ask your server about gluten-free options.","I'm running late, save me a seat by the window if you can!","The museum will be closed on Mondays, except when Monday falls on a public holiday, in which case it closes the following day.","He really dropped the ball on this one, but let's not make a big deal out of it."]),
("中国語","zh",["本店不收现金，请扫码支付。外带请到左侧柜台取餐。"]),
("看板の読みまちがい","en",["CAUTI0N WET FL00R\nPLEASE USE 0THER D00R"])]
name=sys.argv[1]; mt='mt' in name; sec=n=0
for t,_,qs in Q:
    for q in qs:
        p="Translate the following text into Japanese. Note that you should only output the translated result without any additional explanation:\n\n"+q
        b={"messages":[{"role":"user","content":p}],"temperature":0.3,"top_p":0.6,"top_k":20,"repeat_penalty":1.05,"seed":7,"max_tokens":300,"chat_template_kwargs":{"enable_thinking":False}}
        a=time.time()
        try:
            r=json.load(u.urlopen(u.Request("http://127.0.0.1:8080/v1/chat/completions",json.dumps(b).encode(),{"content-type":"application/json"}),timeout=600))
            m=r["choices"][0]["message"]; k=r["usage"]["completion_tokens"]; s=time.time()-a; sec+=s; n+=k
            print(f"TEST [{name}] {t} ({s:.0f}s) {q[:14]!r} >>> "+(m.get("content") or "").replace("\n"," / "),flush=True)
        except Exception as e: print("TEST",name,t,"ERR",e,flush=True)
print(f"TEST [{name}] total {n}tok {n/max(sec,1):.1f}tok/s")
