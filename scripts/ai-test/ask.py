import json,sys,time,urllib.request as u
Q=[("相談","最近、朝起きられなくて一限に遅刻しがちです。無理なく続けられる工夫を3つ、短く教えて。"),
("記録だけで答える","次の「記録」だけを根拠に、短い文章で答えてください。書かれていないことは「記録にありません」と答えてください。\n\n# 記録\n12月3日：合奏の練習。2番のソロがうまくいった。帰りに友だちとラーメン。\n12月5日：レポートが終わらず夜更かし。\n12月8日：映画を見た。久しぶりに泣いた。\n\n質問：いちばん楽しそうだった日はいつ？ あと、12月6日は何をしていた？"),
("敬語のメール","ゼミの先生に、体調不良で明日の発表を来週に延ばしてほしいとお願いするメールを、件名つきで120字くらいで書いて。"),
("条件を守る","冬の休日の過ごしかたを、ちょうど4つ、それぞれ10文字以内で、番号をつけて出して。前置きや説明はいりません。"),
("計算","時給1,150円で、平日は17時から21時半まで週3日、土曜は10時から18時まで（休憩1時間）働きます。1週間の給料はいくら？ 式も見せて。"),
("常識","「情けは人のためならず」の本当の意味を、中学生にもわかるように2文で説明して。"),
("要約","次の文を1文にまとめて。\n来週の合宿ですが、当初は長野の予定でしたが、大雪の予報が出ているため、行き先を静岡に変更します。集合は東京駅の銀の鈴に朝8時で変わりません。バス代は一人3,500円から4,200円に上がりますが、差額は部費から出すので、追加の支払いはありません。"),
("会話","今日ちょっと落ち込むことがあって。話聞いてくれる？")]
name=sys.argv[1]; big='jp' in name; sec=n=0
for t,q in Q:
    b={"messages":[{"role":"system","content":"あなたは親しみやすい日本語のアシスタントです。短く自然に答えてください。"},{"role":"user","content":q}],"temperature":0.4,"top_p":0.9,"seed":7,"max_tokens":1400 if big else 420,"chat_template_kwargs":{"enable_thinking":False,"reasoning_effort":"low"}}
    a=time.time()
    try:
        r=json.load(u.urlopen(u.Request("http://127.0.0.1:8080/v1/chat/completions",json.dumps(b).encode(),{"content-type":"application/json"}),timeout=900))
        m=r["choices"][0]["message"]; k=r["usage"]["completion_tokens"]; s=time.time()-a; sec+=s; n+=k
        print(f"TEST [{name}] {t} ({k}tok {s:.0f}s {r['choices'][0]['finish_reason']}) >>> "+(m.get("content") or "").replace("\n"," / "),flush=True)
        if m.get("reasoning_content"): print(f"TEST [{name}] 考え {len(m['reasoning_content'])}字",flush=True)
    except Exception as e: print("TEST",name,t,"ERR",e,flush=True)
print(f"TEST [{name}] total {n}tok {n/max(sec,1):.1f}tok/s")
