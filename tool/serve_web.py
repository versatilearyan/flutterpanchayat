#!/usr/bin/env python3
"""Serve the Flutter web build and forward /backend/* to the Panchayat backend.

This is the same thing the Next.js app does with its /backend rewrite (next.config.ts) and proxy.ts: the browser
only talks to this server, so the backend needs no CORS change. The Origin header is dropped on forwarded calls,
like proxy.ts does in development.

    flutter build web
    python3 tool/serve_web.py            # http://localhost:8787
    BACKEND_URL=https://xyz.ngrok.app python3 tool/serve_web.py

For real hosting, set up the same rule on your host (Nginx, Vercel, Firebase ...): /backend/* -> the backend.
"""
import http.server
import os
import socket
import ssl
import threading
import urllib.parse
import socketserver
import urllib.error
import urllib.request

BACKEND = os.environ.get("BACKEND_URL", "https://api.panchayat.world").rstrip("/")
if BACKEND.lower().endswith("/api/v1"):
    BACKEND = BACKEND[: -len("/api/v1")]
PORT = int(os.environ.get("PORT", "8787"))
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "web")
PREFIX = "/backend"
# Headers that belong to one connection and must not be passed on
HOP = {"connection", "keep-alive", "proxy-authenticate", "proxy-authorization", "te", "trailers", "transfer-encoding", "upgrade", "host", "origin", "content-length"}


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=ROOT, **kw)

    def _proxy(self):
        url = BACKEND + self.path[len(PREFIX):]
        length = int(self.headers.get("Content-Length") or 0)
        data = self.rfile.read(length) if length else None
        headers = {k: v for k, v in self.headers.items() if k.lower() not in HOP}
        req = urllib.request.Request(url, data=data, headers=headers, method=self.command)
        try:
            with urllib.request.urlopen(req, timeout=120) as res:
                self._reply(res.status, res.headers.items(), res.read())
        except urllib.error.HTTPError as e:
            self._reply(e.code, e.headers.items(), e.read())
        except Exception:
            self._reply(502, [("Content-Type", "application/json")], b'{"message":"The backend could not be reached."}')

    def _reply(self, status, headers, body):
        self.send_response(status)
        for k, v in headers:
            if k.lower() not in HOP:
                self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _websocket(self):
        """Live chat (/backend/ws): pass the WebSocket through as raw bytes, without the page's Origin (the backend
        only allows the real site's address there, exactly as for API calls)."""
        target = urllib.parse.urlsplit(BACKEND)
        secure = target.scheme == "https"
        port = target.port or (443 if secure else 80)
        try:
            up = socket.create_connection((target.hostname, port), timeout=15)
            if secure:
                up = ssl.create_default_context().wrap_socket(up, server_hostname=target.hostname)
            up.settimeout(None)
        except Exception:
            return self.send_error(502)
        lines = [f"GET {self.path[len(PREFIX):]} HTTP/1.1", f"Host: {target.hostname}"]
        lines += [f"{k}: {v}" for k, v in self.headers.items() if k.lower() not in ("host", "origin")]
        up.sendall(("\r\n".join(lines) + "\r\n\r\n").encode())
        down = self.connection

        def pipe(a, b):
            try:
                while True:
                    data = a.recv(65536)
                    if not data:
                        break
                    b.sendall(data)
            except Exception:
                pass
            for x in (a, b):
                try:
                    x.shutdown(socket.SHUT_RDWR)
                except Exception:
                    pass

        t = threading.Thread(target=pipe, args=(up, down), daemon=True)
        t.start()
        pipe(down, up)
        t.join()
        self.close_connection = True

    def _route(self):
        if self.path.startswith(PREFIX + "/") and self.headers.get("Upgrade", "").lower() == "websocket":
            return self._websocket()
        if self.path.startswith(PREFIX + "/"):
            return self._proxy()
        if self.command != "GET" and self.command != "HEAD":
            return self.send_error(405)
        # Single-page app: unknown paths get index.html
        local = os.path.join(ROOT, self.path.split("?")[0].lstrip("/"))
        if not os.path.exists(local):
            self.path = "/index.html"
        return super().do_GET() if self.command == "GET" else super().do_HEAD()

    do_GET = do_HEAD = do_POST = do_PUT = do_PATCH = do_DELETE = lambda self: self._route()


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


if __name__ == "__main__":
    print(f"Panchayat web on http://localhost:{PORT}  (/backend -> {BACKEND})")
    Server(("127.0.0.1", PORT), Handler).serve_forever()
