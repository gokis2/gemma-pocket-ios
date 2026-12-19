"""Loopback-only text-chat gateway. Configure Cloudflare Access BEFORE routing to it."""
import http.client
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

UPSTREAM_PORT = 1234
MODEL = "gemma-4-12b-it-qat"
MAX_BODY = 128 * 1024
CHAT_SLOT = threading.BoundedSemaphore(1)

class Gateway(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def log_message(self, *args):
        pass  # No request bodies, credentials or URLs in logs.

    def reply(self, status, message):
        data = json.dumps({"error": message}).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def auth(self):
        value = self.headers.get("Authorization", "")
        if not value.startswith("Bearer ") or not value[7:].strip() or len(value) > 4096:
            self.reply(401, "Bearer token required")
            return None
        return value

    def do_GET(self):
        if self.path != "/tunel/v1/models":
            return self.reply(404, "Not found")
        auth = self.auth()
        if auth:
            self.forward("GET", "/v1/models", auth)

    def do_POST(self):
        if self.path != "/tunel/v1/chat/completions":
            return self.reply(404, "Not found")
        auth = self.auth()
        if not auth:
            return
        try:
            if self.headers.get("Transfer-Encoding"):
                raise ValueError()
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= MAX_BODY:
                return self.reply(413, "Request too large or empty")
            if self.headers.get_content_type() != "application/json":
                return self.reply(415, "JSON required")
            data = json.loads(self.rfile.read(size))
            if not isinstance(data, dict) or set(data) - {"model", "messages", "stream", "max_tokens"}:
                raise ValueError()
            if data.get("model") != MODEL or data.get("stream") is not True:
                raise ValueError()
            messages = data.get("messages")
            if not isinstance(messages, list) or not 1 <= len(messages) <= 200:
                raise ValueError()
            for m in messages:
                if not isinstance(m, dict) or set(m) != {"role", "content"} or m["role"] not in ("user", "assistant") or not isinstance(m["content"], str):
                    raise ValueError()
            if sum(len(m["content"].encode()) for m in messages) > 48000 or messages[-1]["role"] != "user":
                raise ValueError()
            limit = data.get("max_tokens", 2048)
            if type(limit) is not int or not 1 <= limit <= 2048:
                raise ValueError()
            body = json.dumps({"model": MODEL, "messages": messages, "stream": True, "max_tokens": limit}).encode()
        except (ValueError, TypeError, UnicodeError, OSError):
            return self.reply(400, "Invalid chat request")
        if not CHAT_SLOT.acquire(blocking=False):
            return self.reply(429, "Model busy")
        try:
            self.forward("POST", "/v1/chat/completions", auth, body)
        finally:
            CHAT_SLOT.release()

    def forward(self, method, path, auth, body=None):
        conn = http.client.HTTPConnection("127.0.0.1", UPSTREAM_PORT, timeout=180)
        started = False
        try:
            headers = {"Authorization": auth, "Accept": "text/event-stream" if method == "POST" else "application/json"}
            if body is not None:
                headers["Content-Type"] = "application/json"
            conn.request(method, path, body=body, headers=headers)
            with conn.getresponse() as r:
                if r.status != 200:
                    return self.reply(r.status if r.status in (400, 401, 403, 404, 429) else 502, "Upstream rejected request")
                if method == "GET":
                    data = json.loads(r.read(MAX_BODY))
                    filtered = {"object": "list", "data": [m for m in data["data"] if m.get("id") == MODEL]}
                    payload = json.dumps(filtered).encode()
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Cache-Control", "no-store")
                    self.send_header("Content-Length", str(len(payload)))
                    self.end_headers()
                    started = True
                    self.wfile.write(payload)
                else:
                    if not r.getheader("Content-Type", "").lower().startswith("text/event-stream"):
                        return self.reply(502, "Expected event stream")
                    self.send_response(200)
                    self.send_header("Content-Type", "text/event-stream")
                    self.send_header("Cache-Control", "no-store, no-transform")
                    self.send_header("X-Accel-Buffering", "no")
                    self.end_headers()
                    started = True
                    while line := r.readline(262144):
                        self.wfile.write(line)
                        self.wfile.flush()
        except (OSError, ValueError, KeyError, TypeError, http.client.HTTPException):
            if not started:
                try:
                    self.reply(502, "Local model unavailable")
                except OSError:
                    pass
        finally:
            conn.close()

    def setup(self):
        self.request.settimeout(30)
        super().setup()

if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8787), Gateway).serve_forever()
