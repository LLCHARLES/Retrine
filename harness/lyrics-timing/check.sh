#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/lyrics-timing.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
OUT="$WORK" sh "$HERE/build.sh"
CFFIXED_USER_HOME="$WORK" python3 - "$WORK/timing" <<'PY'
import http.server, threading, subprocess, sys

class Files(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Length", "3")
        self.end_headers()
        self.wfile.write(b"abc" if self.path == "/good/model/tables.json" else b"xyz")

with http.server.HTTPServer(("127.0.0.1", 0), Files) as server:
    worker = threading.Thread(target=server.serve_forever)
    worker.start()
    try:
        sys.exit(subprocess.call([sys.argv[1], f"http://127.0.0.1:{server.server_port}/"]))
    finally:
        server.shutdown()
        worker.join()
PY
