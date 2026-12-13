#!/usr/bin/env python3
"""Fake Anthropic API that records what Claude Code would send to the model.

Every POST body is saved to OUT/reqN.json (with its path and headers in
OUT/reqN.meta.json) and answered with an HTTP 400 error, so the client stops
without retrying and no GPU is used. GET /v1/models answers with a model
list, so the health check of claude-local-task passes.

    python3 -I docs/local-llm/eval/capture-request.py 5898 /tmp/capture &
    CLAUDE_LOCAL_URL=http://127.0.0.1:5898 claude-local -p "hola" --max-turns 1
    jq '.system, .output_config, .thinking' /tmp/capture/req1.json

Listens on 127.0.0.1 only.
"""

import http.server
import json
import os
import sys

PORT = int(sys.argv[1])
OUT = sys.argv[2]
os.makedirs(OUT, exist_ok=True)
count = 0


class Handler(http.server.BaseHTTPRequestHandler):
    def reply(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        global count
        body = self.rfile.read(int(self.headers.get("content-length", 0)))
        count += 1
        with open(os.path.join(OUT, f"req{count}.json"), "wb") as f:
            f.write(body)
        meta = {"path": self.path, "headers": dict(self.headers)}
        meta["headers"].pop("Authorization", None)
        meta["headers"].pop("authorization", None)
        with open(os.path.join(OUT, f"req{count}.meta.json"), "w") as f:
            json.dump(meta, f, indent=1)
        self.reply(
            400,
            {
                "type": "error",
                "error": {"type": "invalid_request_error", "message": "capture only"},
            },
        )

    def do_GET(self):
        if self.path.startswith("/v1/models"):
            self.reply(200, {"object": "list", "data": [{"id": "capture"}]})
        else:
            self.reply(404, {"error": "not found"})

    def log_message(self, *args):
        pass


http.server.HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
