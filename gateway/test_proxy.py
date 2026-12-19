import http.client
import json
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import proxy

class Fake(BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        if self.headers.get("Authorization") != "Bearer test":
            self.send_error(401); return
        self.send_response(200); self.end_headers()
        self.wfile.write(json.dumps({"data": [{"id": proxy.MODEL}, {"id": "other"}]}).encode())
    def do_POST(self):
        if self.headers.get("Authorization") != "Bearer test":
            self.send_error(401); return
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert set(data) == {"model", "messages", "stream", "max_tokens"}
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.end_headers()
        self.wfile.write(b'data: {"choices":[{"delta":{"content":"ok"}}]}\n\ndata: [DONE]\n\n')

class TestGateway(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.up = ThreadingHTTPServer(("127.0.0.1", 0), Fake)
        proxy.UPSTREAM_PORT = cls.up.server_port
        cls.gw = ThreadingHTTPServer(("127.0.0.1", 0), proxy.Gateway)
        for server in (cls.up, cls.gw):
            threading.Thread(target=server.serve_forever, daemon=True).start()
    @classmethod
    def tearDownClass(cls):
        for server in (cls.gw, cls.up): server.shutdown(); server.server_close()
    def request(self, method, path, body=None, token="test"):
        c = http.client.HTTPConnection("127.0.0.1", self.gw.server_port, timeout=5)
        headers = {"Content-Type": "application/json"}
        if token: headers["Authorization"] = "Bearer " + token
        try:
            c.request(method, path, json.dumps(body) if body is not None else None, headers)
            r = c.getresponse()
            return r.status, r.read()
        finally: c.close()
    def test_models(self):
        status, body = self.request("GET", "/tunel/v1/models")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body)["data"], [{"id": proxy.MODEL}])
    def test_no_auth(self):
        self.assertEqual(self.request("GET", "/tunel/v1/models", token=None)[0], 401)
    def test_wrong_auth(self):
        self.assertEqual(self.request("GET", "/tunel/v1/models", token="wrong")[0], 401)
    def test_no_other_routes(self):
        for p in ("/mcp", "/tunel/api/v1/chat", "/tunel/v1/models?x=1", "/tunel/../v1/models"):
            self.assertEqual(self.request("GET", p)[0], 404)
    def valid(self):
        return {"model": proxy.MODEL, "messages": [{"role": "user", "content": "hi"}], "stream": True}
    def test_stream(self):
        status, body = self.request("POST", "/tunel/v1/chat/completions", self.valid())
        self.assertEqual(status, 200)
        self.assertIn(b"[DONE]", body)
    def test_tools_denied(self):
        for key in ("tools", "integrations", "tool_choice"):
            self.assertEqual(self.request("POST", "/tunel/v1/chat/completions", self.valid() | {key: []})[0], 400)
    def test_invalid_model_and_limit(self):
        for extra in ({"model": "other"}, {"max_tokens": 2049}, {"max_tokens": True}, {"stream": False}):
            self.assertEqual(self.request("POST", "/tunel/v1/chat/completions", self.valid() | extra)[0], 400)
    def test_busy(self):
        proxy.CHAT_SLOT.acquire()
        try: self.assertEqual(self.request("POST", "/tunel/v1/chat/completions", self.valid())[0], 429)
        finally: proxy.CHAT_SLOT.release()

if __name__ == "__main__": unittest.main()
