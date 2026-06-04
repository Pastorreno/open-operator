#!/usr/bin/env python3
"""
bridge.py — local command bridge for Melvin (CoachReno bot).

Melvin runs on Vercel. His `run_local` tool POSTs to this bridge so he can
execute shell commands on THIS Mac. Endpoint contract (from api/index.py):

    POST /run
    Header: Authorization: Bearer <BRIDGE_TOKEN>
    Body:   { "command": "<shell command>", "cwd": "~" }
    ->      { "ok": true, "output": "<combined stdout+stderr>", "exit_code": 0 }
    on error: { "ok": false, "error": "<message>" }

SECURITY — read this:
  This runs ARBITRARY shell commands on your Mac. It is protected by:
   * BRIDGE_TOKEN  — a shared secret. The server refuses to start without one,
                     and rejects any request whose Bearer token doesn't match.
   * localhost bind — by default it listens only on 127.0.0.1, so nothing on
                     your LAN or the internet can reach it directly. You expose
                     it to Vercel ONLY through a tunnel (e.g. cloudflared),
                     which connects outbound and forwards to 127.0.0.1.
  Keep BRIDGE_TOKEN long and secret. Anyone with it can run commands here.

Environment variables:
  BRIDGE_TOKEN        (required) shared secret; must equal Vercel's BRIDGE_TOKEN
  BRIDGE_HOST         (default 127.0.0.1) bind address
  BRIDGE_PORT         (default 8765) bind port
  BRIDGE_CMD_TIMEOUT  (default 55) seconds before a command is killed
"""

import os
import sys
import json
import hmac
import subprocess
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKEN = os.environ.get("BRIDGE_TOKEN", "")
HOST = os.environ.get("BRIDGE_HOST", "127.0.0.1")
PORT = int(os.environ.get("BRIDGE_PORT", "8765"))
CMD_TIMEOUT = int(os.environ.get("BRIDGE_CMD_TIMEOUT", "55"))
MAX_OUTPUT = 8000  # keep replies sane for Telegram

if not TOKEN:
    sys.exit("ERROR: BRIDGE_TOKEN env var is required. Refusing to start without a secret.")


def _authorized(headers) -> bool:
    auth = headers.get("Authorization", "")
    prefix = "Bearer "
    if not auth.startswith(prefix):
        return False
    # constant-time comparison to avoid leaking the token via timing
    return hmac.compare_digest(auth[len(prefix):], TOKEN)


class Handler(BaseHTTPRequestHandler):
    server_version = "MelvinBridge/1.0"

    def _json(self, status, body):
        payload = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        # Unauthenticated health check — returns nothing sensitive.
        if self.path in ("/", "/health"):
            self._json(200, {"ok": True, "service": "melvin-bridge"})
            return
        self._json(404, {"ok": False, "error": "not found"})

    def do_POST(self):
        if self.path != "/run":
            self._json(404, {"ok": False, "error": "not found"})
            return
        if not _authorized(self.headers):
            self._json(401, {"ok": False, "error": "unauthorized"})
            return
        try:
            length = int(self.headers.get("Content-Length", 0))
            body = json.loads(self.rfile.read(length) or b"{}")
        except Exception as e:
            self._json(400, {"ok": False, "error": f"bad request: {e}"})
            return

        command = (body.get("command") or "").strip()
        cwd = os.path.expanduser(body.get("cwd") or "~")
        if not command:
            self._json(400, {"ok": False, "error": "no command"})
            return

        try:
            proc = subprocess.run(
                command, shell=True, cwd=cwd,
                capture_output=True, text=True, timeout=CMD_TIMEOUT,
            )
            output = (proc.stdout or "") + (proc.stderr or "")
            if len(output) > MAX_OUTPUT:
                output = output[:MAX_OUTPUT] + "\n...[truncated]"
            self._json(200, {"ok": True, "output": output, "exit_code": proc.returncode})
        except subprocess.TimeoutExpired:
            self._json(200, {"ok": False, "error": f"command timed out after {CMD_TIMEOUT}s"})
        except Exception as e:
            self._json(200, {"ok": False, "error": str(e)})

    def log_message(self, fmt, *args):
        sys.stdout.write("%s - %s\n" % (self.address_string(), fmt % args))


def main():
    httpd = ThreadingHTTPServer((HOST, PORT), Handler)
    print(f"Melvin bridge listening on http://{HOST}:{PORT}  (command timeout {CMD_TIMEOUT}s)")
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        httpd.shutdown()


if __name__ == "__main__":
    main()
