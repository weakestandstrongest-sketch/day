import http.server, time, socketserver
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8"); self.end_headers()
        if self.path != "/": return
        self.wfile.write(("<meta name=viewport content='width=device-width'><body style='margin:0;background:#0f0f0f;color:#fff;font:20px sans-serif'><div style='padding:8px;background:linear-gradient(90deg,#f03,#222 30%,#06f)'>YouTube</div>" + "<p>ページの文字</p>" * 40).encode()); self.wfile.flush()
        for i in range(16): self.wfile.write(("<!--" + "x" * 3000 + "-->").encode()); self.wfile.flush(); time.sleep(0.6)
    def log_message(self, *a): pass
class S(socketserver.ThreadingMixIn, http.server.HTTPServer): daemon_threads = True
S(("127.0.0.1", 8123), H).serve_forever()
