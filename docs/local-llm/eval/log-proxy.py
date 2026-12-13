#!/usr/bin/env python3
"""Logging proxy between Claude Code and a llama server.

Forwards every request to TARGET unchanged and streams the answer back as it
arrives. Each request is saved in OUT as one JSONL file,
<start time>-<n>.jsonl:

    {"t": ..., "kind": "request", "method", "path", "body"}
    {"t": ..., "kind": "status", "status", "headers"}
    {"t": ..., "kind": "chunk", "data"}      one per piece of the stream
    {"t": ..., "kind": "end", "bytes"}

so the full thinking text (Claude Code asks the server to omit it from its
own transcript) and the time of every streamed piece are kept. A gap between
chunks tells a stalled server from a model that is thinking.

    docs/local-llm/eval/log-proxy.py 5890 http://127.0.0.1:8091 OUT &
    CLAUDE_LOCAL_URL=http://127.0.0.1:5890 claude-local -p "hola"

Listens on 127.0.0.1 only. Timestamps are Unix seconds (float).
"""

import http.client
import http.server
import itertools
import json
import os
import sys
import threading
import time
import urllib.parse

PORT = int(sys.argv[1])
TARGET = urllib.parse.urlsplit(sys.argv[2])
OUT = sys.argv[3]
os.makedirs(OUT, exist_ok=True)
counter = itertools.count(1)
HOP = {"connection", "keep-alive", "transfer-encoding", "te", "trailer", "upgrade", "host"}


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def forward(self):
        start = time.time()
        n = next(counter)
        body = self.rfile.read(int(self.headers.get("content-length", 0) or 0))
        path = os.path.join(OUT, time.strftime("%Y%m%d-%H%M%S", time.localtime(start)) + f"-{n:05d}.jsonl")
        with open(path, "w", buffering=1) as log:

            def w(kind, **kw):
                log.write(json.dumps({"t": time.time(), "kind": kind, **kw}) + "\n")

            try:
                text = body.decode()
                parsed = json.loads(text) if text else None
            except (UnicodeDecodeError, json.JSONDecodeError):
                parsed = None
                text = body.decode(errors="replace")
            w("request", method=self.command, path=self.path, body=parsed if parsed is not None else text)
            conn = http.client.HTTPConnection(TARGET.hostname, TARGET.port, timeout=3600)
            headers = {k: v for k, v in self.headers.items() if k.lower() not in HOP}
            try:
                conn.request(self.command, self.path, body=body or None, headers=headers)
                resp = conn.getresponse()
            except OSError as e:
                w("error", error=str(e))
                self.send_error(502, str(e))
                return
            rh = [(k, v) for k, v in resp.getheaders() if k.lower() not in HOP and k.lower() != "content-length"]
            w("status", status=resp.status, headers=dict(rh))
            self.send_response(resp.status)
            for k, v in rh:
                self.send_header(k, v)
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            total = 0
            try:
                while True:
                    data = resp.read1(65536)
                    if not data:
                        break
                    total += len(data)
                    w("chunk", data=data.decode(errors="replace"))
                    self.wfile.write(b"%x\r\n%s\r\n" % (len(data), data))
                    self.wfile.flush()
                self.wfile.write(b"0\r\n\r\n")
                self.wfile.flush()
            except OSError as e:
                w("error", error=str(e))
            finally:
                w("end", bytes=total, seconds=time.time() - start)
                conn.close()

    do_GET = do_POST = do_PUT = do_DELETE = forward


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True


if __name__ == "__main__":
    threading.current_thread().name = "log-proxy"
    Server(("127.0.0.1", PORT), Handler).serve_forever()
