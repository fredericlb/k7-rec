#!/usr/bin/env python3
"""Local stand-in for the web server: serves a folder, rewrites /song/... to the listen page, answers byte ranges.
Usage: Web/listen/dev-server.py ROOT [PORT]   (ROOT holds _listen/ and the mp3 files; port 8080 by default)"""
import os, re, sys
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
port = int(sys.argv[2]) if len(sys.argv) > 2 else 8080

class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *a, **k): super().__init__(*a, directory=root, **k)
    def translate_path(self, path):
        if path.split("?")[0].startswith("/song/"): path = "/_listen/index.html"
        return super().translate_path(path)
    def send_head(self):
        path = self.translate_path(self.path)
        rng = self.headers.get("Range")
        if not rng or not os.path.isfile(path): return super().send_head()
        m = re.match(r"bytes=(\d*)-(\d*)", rng)
        size = os.path.getsize(path)
        start = int(m.group(1)) if m and m.group(1) else 0
        end = int(m.group(2)) if m and m.group(2) else size - 1
        end = min(end, size - 1)
        self.send_response(206)
        self.send_header("Content-Type", self.guess_type(path))
        self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.send_header("Content-Length", str(end - start + 1))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        f = open(path, "rb"); f.seek(start)
        self._left = end - start + 1
        return f
    def copyfile(self, src, dst):
        left = getattr(self, "_left", None)
        while True:
            chunk = src.read(65536 if left is None else min(65536, left))
            if not chunk: break
            dst.write(chunk)
            if left is not None:
                left -= len(chunk)
                if left <= 0: break

ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
