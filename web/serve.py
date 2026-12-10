#!/usr/bin/env python3
"""Static server for the Donghua web build.

Binds to 0.0.0.0 so the sandbox preview proxy can reach it, and sends the
headers a proxied/embedded page needs (no restrictive CSP, no frame blocking).

    python3 web/serve.py [port]
"""

import http.server
import os
import socketserver
import sys
import urllib.parse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = HERE                      # web/ is the site root
DOCS = os.path.join(os.path.dirname(HERE), "docs")
PREVIEW = os.path.join(os.path.dirname(HERE), "preview")


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def translate_path(self, path):
        # `/<docs/x>` is served from the repository's docs/ folder, so the
        # concept-art gallery is reachable from the same preview server.
        clean = urllib.parse.urlsplit(path).path
        if clean.startswith("/docs/"):
            rest = urllib.parse.unquote(clean[len("/docs/"):])
            return os.path.join(DOCS, *[p for p in rest.split("/") if p not in ("..", "")])
        if clean in ("/episode", "/episode/", "/video", "/video/"):
            # A page that is nothing but the episode, for a clean preview.
            return os.path.join(PREVIEW, "index.html")
        if clean.startswith("/preview/"):
            rest = urllib.parse.unquote(clean[len("/preview/"):])
            return os.path.join(PREVIEW, *[p for p in rest.split("/") if p not in ("..", "")])
        return super().translate_path(path)

    # --- Range support -----------------------------------------------------
    # SimpleHTTPRequestHandler ignores Range, so <video> cannot seek and some
    # browsers refuse to start playback at all. Serve 206 slices ourselves.
    def do_GET(self):
        if self.headers.get("Range") and self._is_file(self.translate_path(self.path)):
            return self._send_range()
        return super().do_GET()

    def do_HEAD(self):
        if self.headers.get("Range") and self._is_file(self.translate_path(self.path)):
            return self._send_range(head=True)
        return super().do_HEAD()

    @staticmethod
    def _is_file(path):
        return os.path.isfile(path)

    def _send_range(self, head=False):
        path = self.translate_path(self.path)
        size = os.path.getsize(path)
        header = self.headers.get("Range", "")
        try:
            unit, _, spec = header.partition("=")
            if unit.strip().lower() != "bytes":
                raise ValueError
            start_s, _, end_s = spec.partition("-")
            if start_s.strip():
                start = int(start_s)
                end = int(end_s) if end_s.strip() else size - 1
            else:                                  # suffix form: bytes=-500
                length = int(end_s)
                start = max(size - length, 0)
                end = size - 1
        except ValueError:
            self.send_response(416)
            self.send_header("Content-Range", f"bytes */{size}")
            self.end_headers()
            return None

        start = max(0, min(start, size - 1))
        end = max(start, min(end, size - 1))
        length = end - start + 1

        self.send_response(206)
        self.send_header("Content-Type", self.guess_type(path))
        self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.send_header("Content-Length", str(length))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        if head:
            return None
        with open(path, "rb") as f:
            f.seek(start)
            remaining = length
            while remaining > 0:
                chunk = f.read(min(65536, remaining))
                if not chunk:
                    break
                try:
                    self.wfile.write(chunk)
                except (BrokenPipeError, ConnectionResetError):
                    return None
                remaining -= len(chunk)
        return None

    def end_headers(self):
        # Allow embedding in the preview iframe and give the module loader a
        # sane MIME type for .js.
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Cross-Origin-Opener-Policy", "same-origin-allow-popups")
        self.send_header("Cross-Origin-Embedder-Policy", "unsafe-none")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def guess_type(self, path):
        if path.endswith(".js"):
            return "text/javascript"
        if path.endswith(".wasm"):
            return "application/wasm"
        return super().guess_type(path)

    def log_message(self, fmt, *args):
        sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    with Server(("0.0.0.0", PORT), Handler) as httpd:
        print(f"Donghua web build: http://0.0.0.0:{PORT}/  (root: {ROOT})")
        httpd.serve_forever()
