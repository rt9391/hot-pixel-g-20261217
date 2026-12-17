from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import time
root=Path(__file__).resolve().parent
assets={'/':('text/html; charset=utf-8',(root/'index.html').read_bytes())}
for name in ['Second.png','New.webp','Flow.webp','Review.png','Sheet.png']:
 assets['/'+name]=('image/'+name.split('.')[-1],(root/name).read_bytes())
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in assets:
            self.send_error(404)
            return
        mime,body=assets[self.path]
        self.send_response(200)
        self.send_header('Content-Type',mime)
        self.send_header('Content-Length',str(len(body)))
        self.send_header('Cache-Control','no-store')
        self.end_headers()
        self.wfile.write(body)
    def log_message(self,*args):pass
ThreadingHTTPServer.request_queue_size=64
with ThreadingHTTPServer(('127.0.0.1',49421),Handler) as server:
    server.timeout=1
    end=time.monotonic()+6*3600
    while time.monotonic()<end: server.handle_request()
