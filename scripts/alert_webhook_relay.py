#!/usr/bin/env python3
import json
import os
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer


LISTEN_HOST = "0.0.0.0"
LISTEN_PORT = int(os.getenv("LISTEN_PORT", "8090"))
TARGET_URL = os.getenv("TARGET_URL")
TARGET_SECRET = os.getenv("TARGET_SECRET", "")


class RelayHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_POST(self) -> None:
        if self.path != "/":
            self.send_response(404)
            self.end_headers()
            return

        length = int(self.headers.get("Content-Length", "0") or 0)
        payload = self.rfile.read(length)
        if not TARGET_URL:
            self._send_json(500, {"error": "TARGET_URL not configured"})
            return

        headers = {
            "Content-Type": self.headers.get("Content-Type", "application/json"),
            "User-Agent": "sauron-alert-webhook-relay/1.0",
        }
        if TARGET_SECRET:
            headers["X-SAURON-ALERT-WEBHOOK-SECRET"] = TARGET_SECRET

        try:
            request = urllib.request.Request(
                TARGET_URL,
                data=payload,
                headers=headers,
                method="POST",
            )
            with urllib.request.urlopen(request, timeout=30) as response:
                body = response.read()
                self.send_response(response.getcode())
                self.send_header("Content-Type", response.headers.get("Content-Type", "application/json"))
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                if body:
                    self.wfile.write(body)
                print(f"relayed webhook: status={response.getcode()} size={len(body)}")
        except urllib.error.HTTPError as error:
            message = error.read().decode("utf-8", errors="replace")
            self.send_response(error.code)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps({"error": "upstream_http_error", "status": error.code, "body": message}).encode("utf-8"))
            print(f"relay upstream error: status={error.code} body={message}")
        except Exception as error:
            self.send_response(502)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps({"error": "relay_failed", "message": str(error)}).encode("utf-8"))
            print(f"relay failed: {error}")

    def do_GET(self) -> None:
        if self.path == "/healthz":
            self._send_json(200, {"ok": True})
            return
        self._send_json(405, {"error": "method_not_allowed"})

    def _send_json(self, status: int, payload: dict) -> None:
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt: str, *args) -> None:
        print(fmt % args)


def main() -> int:
    handler = RelayHandler
    server = HTTPServer((LISTEN_HOST, LISTEN_PORT), handler)
    print(f"Starting alert webhook relay on {LISTEN_HOST}:{LISTEN_PORT} -> {TARGET_URL}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("Stopping alert webhook relay.")
        server.shutdown()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
