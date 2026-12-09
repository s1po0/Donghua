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
        return super().translate_path(path)

    def end_headers(self):
        # Allow embedding in the preview iframe and give the module loader a
        # sane MIME type for .js.
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Cross-Origin-Opener-Policy", "same-origin-allow-popups")
        self.send_header("Cross-Origin-Embedder-Policy", "unsafe-none")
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
