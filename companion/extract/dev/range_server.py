"""A tiny read-only HTTP server that honours Range requests and allows CORS,
so the in-browser CASC reader (extract/casc.js) can be tested against a real
WoW install without the File System Access picker (which needs a user gesture).

    python range_server.py "G:/World of Warcraft" 8732

GET on a file with a Range header -> 206 partial; GET on a directory -> the
usual autoindex (so casc.js's list() can read the .idx names); OPTIONS -> CORS
preflight. It serves the game files read-only; nothing is written or uploaded.
"""
import os
import sys
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from functools import partial


class RangeHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Range")
        self.send_header("Access-Control-Expose-Headers", "Content-Range, Content-Length, Accept-Ranges")
        self.send_header("Accept-Ranges", "bytes")
        super().end_headers()

    def do_OPTIONS(self):
        self.send_response(204)
        self.end_headers()

    def do_GET(self):
        rng = self.headers.get("Range")
        path = self.translate_path(self.path)
        if rng and os.path.isfile(path):
            self._serve_range(path, rng)
        else:
            super().do_GET()

    def _serve_range(self, path, rng):
        try:
            size = os.path.getsize(path)
            units, _, rangespec = rng.partition("=")
            start_s, _, end_s = rangespec.partition("-")
            start = int(start_s) if start_s else 0
            end = int(end_s) if end_s else size - 1
            end = min(end, size - 1)
            length = end - start + 1
            with open(path, "rb") as f:
                f.seek(start)
                data = f.read(length)
            self.send_response(206)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        except Exception as e:
            self.send_error(500, str(e))

    def log_message(self, *a):
        pass


if __name__ == "__main__":
    root = sys.argv[1] if len(sys.argv) > 1 else r"G:\World of Warcraft"
    port = int(sys.argv[2]) if len(sys.argv) > 2 else 8732
    os.chdir(root)
    print("serving %s on :%d (Range + CORS)" % (root, port))
    ThreadingHTTPServer(("127.0.0.1", port), partial(RangeHandler)).serve_forever()
