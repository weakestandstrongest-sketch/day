# 乗換案内のかわり（試験用）：決まった形の答えを返す
import json, http.server
from datetime import datetime, timedelta
from urllib.parse import urlparse, parse_qs
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}; o = {}
        if u.path == '/api/nearest': n = float(q['lat']) > 35.708; o = {'address': '東京都墨田区押上1丁目' if n else '東京都千代田区神田', 'stations': [{'name': '押上' if n else '神田(東京都)'}]}
        if u.path == '/api/station': o = {'stations': [{'name': q['name'], 'lat': 35.6938, 'lng': 139.7710}, {'name': q['name'], 'lat': 34.2, 'lng': 135.1}]}
        if u.path == '/api/search':
            T = datetime.strptime(q['date'] + ' ' + q['time'], '%Y-%m-%d %H:%M')
            def mk(a, bus):
                h = lambda x: (T + timedelta(minutes=a + x)).strftime('%H:%M')
                return {'summary': {'dep': h(0), 'arr': h(40), 'duration': '40分', 'transfers': 1, 'fare': 360, 'tags': ['早']}, 'steps': [{'kind': 'station', 'name': q['from'], 'dep': h(0)}, {'kind': 'access', 'walk': True, 'walkMinutes': 8, 'line': '徒歩8分'}, {'kind': 'station', 'name': '見本町/見本バス' if bus else '神田(東京都)', 'arr': h(8), 'dep': h(11)}, {'kind': 'access', 'line': '見本バス・1系統' if bus else '見本線', 'destination': '浅草行', 'color': '' if bus else '#f39700', 'platform': '1番線', 'stops': '6駅', 'stopList': []}, {'kind': 'station', 'name': '浅草', 'arr': h(22), 'dep': h(27)}, {'kind': 'access', 'line': '見本線2', 'destination': '押上行', 'color': '#e85298', 'stops': '2駅'}, {'kind': 'station', 'name': '押上', 'arr': h(33)}, {'kind': 'access', 'walk': True, 'walkMinutes': 7, 'line': '徒歩7分'}, {'kind': 'station', 'name': q['to'], 'arr': h(40)}]}
            o = {'routes': [mk(-60, 0), mk(-45, 1)] if q['type'] == 'arr' else [mk(5, 0), mk(12, 1), mk(25, 0)]}
        b = json.dumps(o, ensure_ascii=False).encode(); self.send_response(200); self.send_header('content-type', 'application/json'); self.end_headers(); self.wfile.write(b)
    def log_message(self, f, *a): open('/tmp/moon/log.txt', 'a').write('http ' + self.path[:140] + '\n')
http.server.ThreadingHTTPServer(('127.0.0.1', 8123), H).serve_forever()
