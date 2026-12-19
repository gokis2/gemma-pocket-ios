import hashlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
import httpx
from fastapi import FastAPI
import host_router as h

class HostTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.key = "a" * 64
        p = Path(self.temp.name) / "key.sha256"
        p.write_text(hashlib.sha256(self.key.encode()).hexdigest())
        self.patch = patch.object(h, "KEY_HASH", p)
        self.patch.start()
        self.app = FastAPI()
        self.app.include_router(h.router)
        self.c = httpx.AsyncClient(transport=httpx.ASGITransport(app=self.app), base_url="http://test")
        self.headers = {"X-Gemma-Gateway-Key": self.key, "Authorization": "Bearer test"}
    async def asyncTearDown(self):
        await self.c.aclose()
        self.patch.stop()
        self.temp.cleanup()
    def upstream(self, req):
        if req.headers.get("Authorization") != "Bearer test":
            return httpx.Response(401)
        if req.url.path == "/v1/models":
            return httpx.Response(200, json={"data":[{"id":h.MODEL},{"id":"other"}]})
        return httpx.Response(200, headers={"content-type":"text/event-stream"}, content=b"data: [DONE]\n\n")
    def fake_client(self):
        return httpx.AsyncClient(transport=httpx.MockTransport(self.upstream), base_url="http://localhost")
    def body(self):
        return {"model":h.MODEL,"messages":[{"role":"user","content":"hi"}],"stream":True}
    async def test_auth(self):
        for headers in ({}, {"Authorization":"Bearer test"}, self.headers | {"X-Gemma-Gateway-Key":"b"*64}):
            self.assertEqual((await self.c.get("/tunel/v1/models",headers=headers)).status_code,401)
    async def test_models(self):
        with patch.object(h,"client",self.fake_client):
            r=await self.c.get("/tunel/v1/models",headers=self.headers)
            self.assertEqual(r.status_code,200)
            self.assertEqual([m["id"] for m in r.json()["data"]],[h.MODEL])
            r=await self.c.get("/tunel/v1/models",headers=self.headers | {"Authorization":"Bearer wrong"})
            self.assertEqual(r.status_code,401)
    async def test_stream(self):
        with patch.object(h,"client",self.fake_client):
            r=await self.c.post("/tunel/v1/chat/completions",headers=self.headers,json=self.body())
            self.assertEqual(r.status_code,200)
            self.assertIn("[DONE]",r.text)
            self.assertFalse(h.SLOT.locked())
    async def test_tools_and_paths(self):
        for extra in ({"tools":[]},{"integrations":[]},{"model":"other"},{"max_tokens":True}):
            r=await self.c.post("/tunel/v1/chat/completions",headers=self.headers,json=self.body()|extra)
            self.assertEqual(r.status_code,400)
        self.assertEqual((await self.c.get("/tunel/mcp",headers=self.headers)).status_code,404)
    async def test_busy(self):
        await h.SLOT.acquire()
        try:
            r=await self.c.post("/tunel/v1/chat/completions",headers=self.headers,json=self.body())
            self.assertEqual(r.status_code,429)
        finally: h.SLOT.release()

if __name__ == "__main__": unittest.main()
