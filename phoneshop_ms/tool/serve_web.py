"""Serves a Flutter web build for testing, telling the browser to check for a
new version on every load (plain `python -m http.server` lets Chrome keep an
old main.dart.js for hours, so a fresh build doesn't show up).

    python3 tool/serve_web.py <port> <folder> [bind address]
"""
import functools
import http.server
import sys


class NoCacheHandler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        # Always ask the server first; unchanged files still come back as 304
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


def main():
    port = int(sys.argv[1])
    folder = sys.argv[2]
    bind = sys.argv[3] if len(sys.argv) > 3 else "127.0.0.1"
    handler = functools.partial(NoCacheHandler, directory=folder)
    with http.server.ThreadingHTTPServer((bind, port), handler) as server:
        print(f"Serving {folder} on http://{bind}:{port} (no-cache)", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
