#!/usr/bin/env python3
import json
import os
import random
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer


METRICS_PORT = int(os.getenv("WORKER_METRICS_PORT", "8000"))
LOKI_PUSH_URL = os.getenv("LOKI_PUSH_URL", "")
TEMPO_ENDPOINT = os.getenv("TEMPO_ENDPOINT", "")
TRACE_INTERVAL_SECONDS = int(os.getenv("TRACE_INTERVAL_SECONDS", "90"))
LOKI_PUSH_INTERVAL_SECONDS = int(os.getenv("LOKI_PUSH_INTERVAL_SECONDS", "10"))
CYCLE_SECONDS = int(os.getenv("CYCLE_SECONDS", "10"))
BURST_INTERVAL_SECONDS = int(os.getenv("ERROR_BURST_INTERVAL_SECONDS", "300"))
BURST_DURATION_SECONDS = int(os.getenv("ERROR_BURST_DURATION_SECONDS", "75"))


state = {
    "start_at": time.time(),
    "heartbeat": 0,
    "errors": 0,
    "noop_errors": 0,
    "batches": 0,
    "loki_lines": 0,
    "last_trace": 0,
    "last_burst": 0,
}


def _now_nanos() -> int:
    return int(time.time() * 1_000_000_000)


def _new_trace_id() -> str:
    # Tempo expects lowercase hex strings for trace IDs.
    return f"{int.from_bytes(os.urandom(16), 'big'):032x}"


def _new_span_id() -> str:
    # Tempo expects lowercase hex strings for span IDs.
    return f"{int.from_bytes(os.urandom(8), 'big'):016x}"


def _push_json(url: str, payload: dict, timeout: int = 5) -> bool:
    body = json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(
        url,
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            response.read()
            return 200 <= response.status < 300
    except Exception as exc:
        print(f"push failed: {url}: {exc}")
        return False


def _push_loki_line(level: str, message: str) -> None:
    if not LOKI_PUSH_URL:
        return

    stream = {
        "job": "sauron-sandbox-worker",
        "service": "sandbox-observability-worker",
        "level": level,
    }
    values = [[str(_now_nanos()), json.dumps({"msg": message})]]
    payload = {"streams": [{"stream": stream, "values": values}]}
    if _push_json(LOKI_PUSH_URL, payload):
        state["loki_lines"] += 1


def _emit_trace() -> None:
    if not TEMPO_ENDPOINT:
        return

    now_ms = _now_nanos()
    span_ms = random.randint(80_000_000, 220_000_000)
    child_status = random.randint(200, 599)
    is_error = random.random() < 0.2

    trace_id = _new_trace_id()
    span_id = _new_span_id()
    child_span_id = _new_span_id()

    start_time = now_ms - span_ms
    error_code = random.choice([0, 1, 2, 3]) if is_error else 0

    payload = {
        "resourceSpans": [
            {
                "resource": {
                    "attributes": [
                        {"key": "service.name", "value": {"stringValue": "sauron-sandbox-worker"}},
                        {"key": "service.namespace", "value": {"stringValue": "sauron-sandbox"}},
                        {"key": "deployment.environment", "value": {"stringValue": "sandbox"}},
                    ]
                },
                "scopeSpans": [
                    {
                        "scope": {"name": "sandbox-worker"},
                        "spans": [
                            {
                                "traceId": trace_id,
                                "spanId": span_id,
                                "name": "sandbox.observation",
                                "startTimeUnixNano": str(start_time),
                                "endTimeUnixNano": str(now_ms),
                                "kind": 2,
                                "attributes": [
                                    {"key": "error", "value": {"boolValue": is_error}},
                                    {"key": "http.status_code", "value": {"intValue": str(child_status)}},
                                    {"key": "error.code", "value": {"intValue": str(error_code)}},
                                ],
                                "status": {"code": "ERROR" if is_error else "OK"},
                            },
                            {
                                "traceId": trace_id,
                                "spanId": child_span_id,
                                "parentSpanId": span_id,
                                "name": "sandbox.storageQuery",
                                "startTimeUnixNano": str(start_time + int(span_ms / 2)),
                                "endTimeUnixNano": str(start_time + int(span_ms * 0.9)),
                                "kind": 3,
                                "attributes": [
                                    {"key": "db.system", "value": {"stringValue": "postgresql"}},
                                    {"key": "db.statement", "value": {"stringValue": "SELECT 1"}},
                                ],
                                "status": {"code": "OK"},
                            },
                        ],
                    }
                ],
            }
        ]
    }
    if _push_json(TEMPO_ENDPOINT, payload, timeout=4):
        state["last_trace"] = int(time.time())


def _is_burst(now: float) -> bool:
    window = now - state["start_at"]
    return (window % BURST_INTERVAL_SECONDS) < BURST_DURATION_SECONDS


def _snapshot_state() -> str:
    burst = _is_burst(time.time())
    return "\n".join(
        [
            "# HELP sandbox_worker_heartbeat_total Total synthetic worker heartbeat events.",
            "# TYPE sandbox_worker_heartbeat_total counter",
            f'sandbox_worker_heartbeat_total{{instance="sandbox-sandbox"}} {state["heartbeat"]}',
            "# HELP sandbox_worker_error_events_total Synthetic error events.",
            "# TYPE sandbox_worker_error_events_total counter",
            f'sandbox_worker_error_events_total{{instance="sandbox-sandbox"}} {state["errors"]}',
            "# HELP sandbox_worker_noop_events_total Synthetic non-opted alert evidence signals.",
            "# TYPE sandbox_worker_noop_events_total counter",
            f'sandbox_worker_noop_events_total{{instance="sandbox-sandbox"}} {state["noop_errors"]}',
            "# HELP sandbox_worker_batches_total Fake processing batches.",
            "# TYPE sandbox_worker_batches_total counter",
            f'sandbox_worker_batches_total{{instance="sandbox-sandbox"}} {state["batches"]}',
            "# HELP sandbox_worker_loki_lines_pushed_total Total pushed loki lines.",
            "# TYPE sandbox_worker_loki_lines_pushed_total counter",
            f'sandbox_worker_loki_lines_pushed_total{{instance="sandbox-sandbox"}} {state["loki_lines"]}',
            "# HELP sandbox_worker_in_burst_mode Whether the worker is in an error burst window.",
            "# TYPE sandbox_worker_in_burst_mode gauge",
            f'sandbox_worker_in_burst_mode{{instance="sandbox-sandbox"}} {1 if burst else 0}',
        ]
    )


class MetricsHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/metrics":
            self.send_response(404)
            self.end_headers()
            return

        body = _snapshot_state().encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt: str, *args) -> None:
        print(fmt % args)


def _worker_loop():
    last_loki_push = 0.0
    last_trace_emit = 0.0
    next_message = time.time()

    while True:
        now = time.time()
        state["heartbeat"] += 1
        state["batches"] += 1
        burst = _is_burst(now)

        if burst:
            burst_errors = random.randint(1, 3)
            state["errors"] += burst_errors
            if now - state["last_burst"] >= BURST_INTERVAL_SECONDS:
                state["last_burst"] = now
                _push_loki_line("warning", "error burst cycle started")
                print("starting synthetic error burst")
            _push_loki_line("error", f"burst errors count={burst_errors}")
            if random.random() < 0.5:
                _push_loki_line("error", "simulated timeout while calling fake database")
        else:
            if now - next_message >= 25:
                _push_loki_line("info", "worker idle heartbeat")
                next_message = now + random.randint(5, 40)

        # non-opted signal used by the non-opted alert rule
        state["noop_errors"] += 1

        if now - last_loki_push >= LOKI_PUSH_INTERVAL_SECONDS:
            _push_loki_line("info", "periodic worker tracepoint")
            last_loki_push = now

        if now - last_trace_emit >= TRACE_INTERVAL_SECONDS:
            _emit_trace()
            last_trace_emit = now

        time.sleep(CYCLE_SECONDS)


def main() -> int:
    thread = threading.Thread(target=_worker_loop, daemon=True)
    thread.start()

    metrics_server = HTTPServer(("0.0.0.0", METRICS_PORT), MetricsHandler)
    print(f"starting sandbox observability worker metrics on :{METRICS_PORT}")
    print(f"loki push url: {LOKI_PUSH_URL or 'disabled'}")
    print(f"tempo endpoint: {TEMPO_ENDPOINT or 'disabled'}")
    try:
        metrics_server.serve_forever()
    except KeyboardInterrupt:
        print("stopping sandbox observability worker")
        metrics_server.shutdown()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
