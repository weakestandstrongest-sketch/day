#!/usr/bin/env python3
"""かな漢字変換で候補を並べ直す言語モデル（mitsume-v1-nano, Apache-2.0）を、8ビットにまとめて native/hibi-keys に置く。
使いかた: make-kana-lm.py [もうある重みの置き場]。標準の Python だけで動く。"""
import array, hashlib, json, os, struct, sys, urllib.request
REV = '439969321d08f1a198bb0ce77cb933d98b35bd3f'; BASE = f'https://huggingface.co/sizumita/mitsume-v1-nano/resolve/{REV}/'
OUT = os.path.join(os.path.dirname(__file__), '../native/hibi-keys/Sources/HibiKeysCore/Resources/model/kana.hlm')
SHA = '9b0d6f1d37e078b18795e8ef85c0a7c395c9e804768306ed5da36820bb362e34'
def get(n):
    if len(sys.argv) > 1: return open(os.path.join(sys.argv[1], n), 'rb').read()
    for t in range(4):
        try: return urllib.request.urlopen(urllib.request.Request(BASE + n, headers={'User-Agent': 'generic-client'}), timeout=120).read()
        except Exception as e: err = e
    raise err
if SHA and os.path.exists(OUT) and hashlib.sha256(open(OUT, 'rb').read()).hexdigest() == SHA: print('あります'); sys.exit()
raw, voc = get('model.safetensors'), json.loads(get('vocab.json')); n = struct.unpack('<Q', raw[:8])[0]; head = json.loads(raw[8:8 + n]); raw = raw[8 + n:]
def t(k):
    h = head['lm.shared.' + k]; assert h['dtype'] == 'F16'; a, b = h['data_offsets']; return h['shape'], array.array('f', struct.unpack(f'<{(b - a) // 2}e', raw[a:b]))
out = bytearray()
def put(b): out.extend(b); out.extend(b'\0' * (-len(out) % 64))
def mat(shape, v):
    r, c = shape; s = array.array('f'); w = array.array('b')
    for i in range(r):
        x = v[i * c:i * c + c]; m = max(max(x), -min(x)) / 127 or 1e-9; s.append(m); w.extend([max(-127, min(127, round(y / m))) for y in x])
    put(s.tobytes()); put(w.tobytes())
def turn(shape, v): r, c = shape; return [c, r], array.array('f', [v[i * c + j] for j in range(c) for i in range(r)])
put(struct.pack('<4sI', b'HLM1', len(voc))); p = sorted((ord(c), i + 5) for i, c in enumerate(voc))
put(struct.pack(f'<{len(p)}I', *[a for a, _ in p])); put(struct.pack(f'<{len(p)}H', *[b for _, b in p]))
mat(*t('emb_head.weight')); mat(*t('emb_tail.weight')); mat(*turn(*t('emb_tail_proj.weight')))
for i in range(2): mat(*t(f'attns.{i}.qkv.weight')); mat(*t(f'attns.{i}.proj.weight'))
for i in range(6):
    for k in ('gate', 'up', 'down'): mat(*t(f'ffns.{i}.fc_{k}.weight'))
    for k in ('ln1', 'ln2'): put(t(f'layers.{i}.{k}.weight')[1].tobytes())
put(t('norm.weight')[1].tobytes()); d = hashlib.sha256(out).hexdigest(); print('SHA', d, len(out))
if SHA and d != SHA: sys.exit('中身が、確かめたものとちがいます')
open(OUT, 'wb').write(out)
