# 天気の試験用の見本（全部つくりもの）：気象庁・Open-Meteo と同じ形の答えと、色の点のタイル
import json, math, struct, zlib, http.server, sys
from datetime import datetime, timedelta, timezone
from urllib.parse import urlparse, parse_qs
Z = timezone.utc; NOW = datetime.now(Z).replace(second=0, microsecond=0); NOW -= timedelta(minutes=NOW.minute % 5)
st = lambda d: d.strftime('%Y%m%d%H%M%S')
hr = NOW.replace(minute=0)
RAIN = [(242,242,255),(160,210,255),(33,140,255),(0,65,255),(250,245,0),(255,153,0),(255,40,0),(180,0,104)]
def noise(x, y):
    def h(a, b): n = math.sin(a * 127.1 + b * 311.7) * 43758.5453; return n - math.floor(n)
    i, j = math.floor(x), math.floor(y); f, g = x - i, y - j; f = f*f*(3-2*f); g = g*g*(3-2*g)
    return (h(i,j)*(1-f)+h(i+1,j)*f)*(1-g)+(h(i,j+1)*(1-f)+h(i+1,j+1)*f)*g
def png(px):
    raw = b''.join(b'\0' + bytes(px[y*1024:(y+1)*1024]) for y in range(256))
    c = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    return b'\x89PNG\r\n\x1a\n' + c(b'IHDR', struct.pack('>IIBBBBB', 256, 256, 8, 6, 0, 0, 0)) + c(b'IDAT', zlib.compress(raw, 1)) + c(b'IEND', b'')
MEMO = {}
def tile(kind, valid, z, x, y):
    k = (kind, valid, z, x, y)
    if k in MEMO: return MEMO[k]
    t = (datetime.strptime(valid, '%Y%m%d%H%M%S').replace(tzinfo=Z) - NOW).total_seconds() / 3600
    n = 2 ** z; px = bytearray(256 * 1024); S = 8
    for j in range(0, 256, S):
        la = math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * (y + (j + S / 2) / 256) / n))))
        for i in range(0, 256, S):
            lo = (x + (i + S / 2) / 256) / n * 360 - 180; a = 255
            u, v = lo - t * .35, la - t * .12
            w = noise(u * 1.1, v * 1.4) * .6 + noise(u * 4, v * 5) * .3 + noise(u * 14, v * 16) * .1
            if kind in ('hrpns', 'rasrf'):
                q = int((w - .5) / .06); 
                if q < 0: continue
                c = RAIN[min(7, q)]
            elif kind == 'snowd':
                q = int((la - 34.6) / 1.1 + (138.5 - lo) * .5 + w * 2)
                if q < 1: continue
                c = RAIN[min(7, q)]
            elif kind == 'wm': c = [(255,170,0),(170,170,170),(0,65,255),(160,210,255),(242,242,255)][min(4, int(max(0, w * 3.4 + (la - 35.5) * .5)))]
            elif kind == 'temp': c = (0,150,255) if la > 36.6 else (185,235,255) if la > 35.9 else (255,255,240)
            else: g = int(30 + 200 * max(0, w - .3)); c = (g, g + 8, min(255, g + 30))
            for jj in range(S):
                o = ((j + jj) * 256 + i) * 4; px[o:o + 4 * S] = bytes(c + (a,)) * S
    MEMO[k] = png(px); return MEMO[k]
def fc(q):
    las = q['latitude'].split(','); 
    if len(las) > 1:
        t0 = datetime.now(Z).replace(hour=0, minute=0, second=0, microsecond=0); ts = [int((t0 + timedelta(hours=h)).timestamp()) for h in range(96)]; o = []
        for la, lo in zip(map(float, las), map(float, q['longitude'].split(','))):
            sp, di = [], []
            for h in range(96):
                dx, dy = lo - (138 + h * .2), la - (37 + h * .05); r = math.hypot(dx, dy) + .5; sp.append(round(22 * math.exp(-((r - 5) / 7) ** 2) + 2, 1)); di.append(round((math.degrees(math.atan2(dx, dy)) + 90 + 180) % 360))
            o.append({'latitude': la, 'longitude': lo, 'hourly': {'time': ts, 'wind_speed_10m': sp, 'wind_direction_10m': di}})
        return o
    J = timezone(timedelta(hours=9)); d0 = (datetime.now(J) - timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
    H = {k: [] for k in 'time temperature_2m apparent_temperature relative_humidity_2m dew_point_2m precipitation precipitation_probability snowfall snow_depth weather_code pressure_msl cloud_cover visibility wind_speed_10m wind_direction_10m wind_gusts_10m uv_index is_day'.split()}
    D = {k: [] for k in 'time weather_code temperature_2m_max temperature_2m_min precipitation_sum precipitation_probability_max sunrise sunset'.split()}
    for d in range(11):
        day = d0 + timedelta(days=d); T, R, C = [], [], []
        for h in range(24):
            t = 7 + math.sin(d * 1.3) * 3 + 5.5 * math.cos((h - 14) / 24 * 2 * math.pi) + noise(d * 3 + h * .4, 2) * 1.6
            wet = max(0, 1 - abs(h - 17) / 4) * 4.2 if d in (1, 5) else max(0, 1 - abs(h - 8) / 5) * 2.5 if d == 3 else 0
            cl = min(100, 12 + wet * 60 + (45 if d in (2, 6) else 0) + (55 if d in (1, 5) and h > 12 else 0)); sn = d == 3
            code = (73 if sn else 65 if wet > 3 else 63 if wet > 1 else 61) if wet > .2 else 3 if cl > 60 else 2 if cl > 35 else 0
            w = 2 + 5 * math.exp(-((h - 16) / 5) ** 2)
            for k, v in dict(time=(day + timedelta(hours=h)).strftime('%Y-%m-%dT%H:%M'), temperature_2m=round(t, 1), apparent_temperature=round(t - w * .5, 1), relative_humidity_2m=round(55 + wet * 9), dew_point_2m=round(t - 7, 1), precipitation=round(wet, 1), precipitation_probability=min(95, round(wet * 40 + cl * .2)), snowfall=round(wet * .7, 1) if sn else 0, snow_depth=.04 if sn else 0, weather_code=code, pressure_msl=1016 - w, cloud_cover=round(cl), visibility=24000 - wet * 4500, wind_speed_10m=round(w, 1), wind_direction_10m=(h * 14) % 360, wind_gusts_10m=round(w * 1.8, 1), uv_index=round(max(0, 4 * math.cos((h - 12) / 12 * math.pi)), 1), is_day=int(7 <= h < 17)).items(): H[k].append(v)
            T.append(t); R.append(wet); C.append(code)
        for k, v in dict(time=day.strftime('%Y-%m-%d'), weather_code=max(C), temperature_2m_max=round(max(T), 1), temperature_2m_min=round(min(T), 1), precipitation_sum=round(sum(R), 1), precipitation_probability_max=min(95, round(max(R) * 40 + 5)), sunrise=day.strftime('%Y-%m-%dT06:50'), sunset=day.strftime('%Y-%m-%dT16:36')).items(): D[k].append(v)
    return {'utc_offset_seconds': 32400, 'hourly': H, 'daily': D}
def slot(b, v, e, m='none'): return {'basetime': st(b), 'validtime': st(v), 'member': m, 'elements': e}
STORM = [False]; SERVED = {}
def tc():
    J = timezone(timedelta(hours=9)); p = []
    for i, h in enumerate([0, 1, 24, 48, 72]):
        c = [24 + h * .09, 131 + h * .05 + (h / 30) ** 2]; o = {'part': '実況' if not h else '予報', 'advancedHours': h, 'validtime': {'JST': (NOW + timedelta(hours=h)).astimezone(J).strftime('%Y-%m-%dT%H:%M:%S+09:00')}, 'center': c}
        if not h: o.update(track={'preTyphoon': [[14, 142], [16, 139]], 'typhoon': [[16, 139], [19, 135], [22, 132.4], c]}, galeWarningArea={'center': c, 'radius': 440000}, stormWarningArea={'center': c, 'radius': 170000})
        if h > 1: o.update(probabilityCircle={'radius': 60000 + h * 4500}, stormWarningArea={'center': c, 'radius': 230000 + h * 4500})
        p.append(o)
    return [{'part': 'title', 'typhoonNumber': '2699', 'name': {'jp': 'ミホン'}}] + p
def iso(h): return (NOW - timedelta(hours=h)).astimezone(timezone(timedelta(hours=9))).strftime('%Y-%m-%dT%H:%M:%S+09:00')
AREA = {'centers': {'010300': {'name': '関東甲信地方'}}, 'offices': {'130000': {'name': '東京都', 'parent': '010300'}}, 'class10s': {'130010': {'name': '東京地方', 'parent': '130000'}}, 'class15s': {'130011': {'name': '２３区西部', 'parent': '130010'}}, 'class20s': {'1310100': {'name': '千代田区', 'parent': '130011'}, '1310200': {'name': '中央区', 'parent': '130011'}, '1310300': {'name': '港区', 'parent': '130011'}}}
def warn(h, *k): return {'reportDatetime': iso(h), 'headlineText': '見本', 'warning': {'class10Items': [{'areaCode': '130010', 'kinds': list(k)}], 'class20Items': [{'areaCode': c, 'kinds': list(k)} for c in AREA['class20s']]}}
WARN = [warn(3, {'code': '14', 'status': '発表'}), warn(5, {'code': '06', 'status': '発表'}, {'code': '12', 'status': '解除'}), warn(30, {'code': '15', 'status': '解除'}), warn(28, {'code': '21', 'status': '継続'}), warn(50, {'status': '発表警報・注意報はなし'})]
def info(n, h, t, a, ty, ev): return {'controlTitle': '地方気象解説情報', 'headTitle': t, 'reportDatetime': iso(h), 'areaType': ty, 'areaCodes': [a], 'jsonName': n, 'eventId': ev}
INFO = [info('a1', 2, '関東甲信地方気象解説情報（大雪）', '010300', 'centers', 'E1'), info('a0', 9, '関東甲信地方気象解説情報（大雪）', '010300', 'centers', 'E1'), info('a2', 26, '全般気象解説情報（大雪・高波）', '010000', 'japan', 'E2'), info('a3', 4, '東京都気象解説情報（大雪）', '130000', 'offices', 'E3')]
DEN = {'headlineText': '見本の地方では、明日の明け方にかけて、大雪による交通障害に警戒してください。電線への着雪や、なだれにも注意が必要です。', 'meteorologicalInfos': [{'type': '概況', 'info': [{'item': [{'property': [{'type': '気象概況', 'textHonbun': '見本の低気圧が、発達しながら本州の南を進む見込みです。'}]}]}]}]}
def qk(e, h, a, m, x, cod, it): return {'eid': e, 'at': iso(h), 'ttl': '震源・震度情報' if a else '震度速報', 'anm': a, 'mag': m, 'maxi': x, 'cod': cod, 'int': it}
IT = [{'code': '13', 'maxi': '3', 'city': [{'code': '1310100', 'maxi': '3'}, {'code': '1310200', 'maxi': '2'}, {'code': '1310300', 'maxi': '2'}]}]
QUAKE = [qk('1', .5, '見本県沖', '4.9', '3', '+35.2+140.6-40000/', IT), qk('1', .5, '', '', '3', '', IT), qk('2', 7, '見本県北部', '6.1', '5+', '+40.7+140.8-10000/', [{'code': '02', 'maxi': '5+', 'city': []}]), qk('3', 31, '見本湾', '2.8', '1', '+34.7+135.2+0/', [{'code': '28', 'maxi': '1', 'city': []}])]
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        u = urlparse(self.path); p = u.path.strip('/').split('/'); q = {k: v[0] for k, v in parse_qs(u.query).items()}; b = None; o = None; ct = 'application/json'
        if u.path == '/v1/forecast': o = fc(q)
        elif u.path == '/served': o = dict(SERVED); SERVED.clear(); open('/tmp/moon/log.txt', 'a').write('served ' + json.dumps(o) + '\n')
        elif u.path == '/storm': STORM[0] = True; o = 1
        elif u.path.endswith('targetTimes_N1.json'): o = [slot(NOW - timedelta(minutes=5 * i), NOW - timedelta(minutes=5 * i), ['hrpns']) for i in range(37)]
        elif u.path.endswith('targetTimes_N2.json'): o = [slot(NOW, NOW + timedelta(minutes=5 * i), ['hrpns']) for i in range(1, 13)]
        elif 'rasrf/targetTimes' in u.path: o = [slot(hr - timedelta(hours=i), hr - timedelta(hours=i), ['rasrf']) for i in range(12)] + [slot(NOW, NOW + timedelta(hours=i), ['rasrf'], 'immed') for i in range(1, 7)] + [slot(hr, hr + timedelta(hours=i), ['rasrf']) for i in range(7, 16)]
        elif 'wdist/targetTimes' in u.path: b0 = hr - timedelta(hours=hr.hour % 3); o = [slot(b0, b0 + timedelta(hours=3 * i), ['temp'] + (['wm'] if i else [])) for i in range(12)]
        elif 'snow/targetTimes' in u.path: o = [slot(hr - timedelta(hours=i), hr - timedelta(hours=i), ['snowd']) for i in range(24)] + [slot(hr, hr + timedelta(hours=i), ['snowd']) for i in range(1, 7)]
        elif 'targetTimes_fd' in u.path: t = NOW - timedelta(minutes=NOW.minute % 10 + 10); o = [slot(t - timedelta(minutes=10 * i), t - timedelta(minutes=10 * i), []) for i in range(144)]
        elif u.path.endswith('targetTc.json'): o = [{'tropicalCyclone': 'TC2699', 'category': 'TY'}] if STORM[0] else []
        elif u.path.endswith('TC2699/forecast.json'): o = tc()
        elif u.path.endswith('TC2699/specifications.json'): o = [{'part': 'title', 'typhoonNumber': '2699', 'name': {'jp': 'ミホン'}}, {'part': '実況', 'advancedHours': 0, 'scale': '大型', 'intensity': '強い', 'pressure': '965', 'maximumWind': {'sustained': {'m/s': '35'}, 'gust': {'m/s': '50'}}}]
        elif u.path.endswith('area.json'): o = AREA
        elif 'warning/data/r8' in u.path: o = WARN
        elif u.path.endswith('information.json'): o = INFO
        elif '/denbun/' in u.path: o = DEN
        elif 'quake/data/list' in u.path: o = QUAKE
        elif 'overview_forecast' in u.path: o = {'publishingOffice': '見本気象台', 'reportDatetime': '2026-12-30T16:35:00+09:00', 'targetArea': '見本', 'headlineText': '', 'text': '　本州付近は、低気圧や前線の影響を受けています。\n\n　見本の地方は、昼すぎまで晴れ、夕方から雨となるでしょう。\n　明日は、高気圧におおわれて晴れる見込みです。'}
        elif len(p) > 8 and p[-1].split('.')[0].isdigit():
            y = int(p[-1].split('.')[0]); x, z, k = int(p[-2]), int(p[-3]), p[-4]; v = [s for s in p if len(s) == 14 and s.isdigit()][-1]; b = tile(k, v, z, x, y); SERVED[f'{k} z{z}'] = SERVED.get(f'{k} z{z}', 0) + 1; ct = 'image/png'
        if o is not None: b = json.dumps(o, ensure_ascii=False).encode()
        self.send_response(200 if b else 404); self.send_header('content-type', ct); self.send_header('content-length', str(len(b or b''))); self.end_headers(); self.wfile.write(b or b'')
    def log_message(self, f, *a):
        if 'png' not in self.path and 'jpg' not in self.path or self.path.count('/') < 9: open('/tmp/moon/log.txt', 'a').write('http ' + self.path[:110] + '\n')
if __name__ == '__main__': http.server.ThreadingHTTPServer(('127.0.0.1', 8124), H).serve_forever()
