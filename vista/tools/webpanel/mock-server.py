#!/usr/bin/env python3
"""Serves Vista's web remote (extracted from Sources/Vista/WebPanel.swift) backed by the real show logic
(`VistaCheck --repl`), so the page can be tested without a Mac.  Usage: mock-server.py <VistaCheck binary> <port>"""
import http.server, json, os, subprocess, sys, threading

here = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(here, '../../Sources/Vista/WebPanel.swift'), encoding='utf-8').read()
HTML = src[src.index('#"""\n') + 5: src.rindex('\n"""#')].encode()
PREVIEW = open(os.path.join(here, '../../docs/preview-sheet.png'), 'rb').read()

repl = subprocess.Popen([sys.argv[1], '--repl'], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
first = repl.stdout.readline()
lock = threading.Lock()
commands = []          # every command the page sent, for the test to inspect

def ask(line):
    with lock:
        repl.stdin.write(line + '\n'); repl.stdin.flush()
        return repl.stdout.readline().encode()

class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send(self, code, ctype, body):
        self.send_response(code); self.send_header('Content-Type', ctype); self.send_header('Content-Length', str(len(body)))
        self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        p = self.path.split('?')[0]
        if p in ('/', '/index.html'): self.send(200, 'text/html; charset=utf-8', HTML)
        elif p == '/api/state': self.send(200, 'application/json', ask(''))
        elif p == '/preview.jpg': self.send(200, 'image/png', PREVIEW)
        elif p == '/test/commands': self.send(200, 'application/json', json.dumps(commands).encode())
        else: self.send(404, 'text/plain', b'Not found')
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get('Content-Length', 0))).decode()
        if self.path == '/api/command':
            commands.append(json.loads(body))
            self.send(200, 'application/json', ask(json.dumps(json.loads(body))))
        else: self.send(404, 'text/plain', b'Not found')

http.server.ThreadingHTTPServer(('127.0.0.1', int(sys.argv[2])), H).serve_forever()
