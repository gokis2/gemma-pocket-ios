"""FastAPI router for the existing host. No Cloudflare config changes needed."""
import asyncio
import hashlib
import hmac
import json
import os
from pathlib import Path

import httpx
from fastapi import APIRouter, Request
from fastapi.responses import JSONResponse, StreamingResponse

router = APIRouter(prefix="/tunel", include_in_schema=False)
MODEL = "gemma-4-12b-it-qat"
KEY_HASH = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "PersonalMCP" / "gemma-pocket-gateway.sha256"
SLOT = asyncio.Lock()
MAX_BODY = 128 * 1024

def error(status, message):
    return JSONResponse({"error": message}, status_code=status, headers={"Cache-Control": "no-store"})

def authorize(request):
    key = request.headers.get("x-gemma-gateway-key", "")
    bearer = request.headers.get("authorization", "")
    if len(key) != 64 or not key.isascii() or not bearer.startswith("Bearer ") or not bearer[7:].strip() or len(bearer) > 4096:
        return None
    try:
        expected = KEY_HASH.read_text(encoding="ascii").strip()
    except (OSError, UnicodeError):
        return None
    if not hmac.compare_digest(hashlib.sha256(key.encode()).hexdigest(), expected):
        return None
    return bearer

def validate(data):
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
    return {"model": MODEL, "messages": messages, "stream": True, "max_tokens": limit}

def client():
    return httpx.AsyncClient(base_url="http://127.0.0.1:1234", timeout=httpx.Timeout(180, connect=5), trust_env=False, follow_redirects=False)

def upstream_error(status):
    return error(status if status in (400, 401, 403, 404, 429) else 502, "Upstream rejected request")

@router.get("/v1/models")
async def models(request: Request):
    auth = authorize(request)
    if not auth:
        return error(401, "Unauthorized")
    if request.url.query:
        return error(400, "Query not supported")
    try:
        async with client() as c:
            r = await c.get("/v1/models", headers={"Authorization": auth})
            if r.status_code != 200:
                return upstream_error(r.status_code)
            data = r.json()
            return JSONResponse({"object": "list", "data": [{"id": m["id"], "object": "model"} for m in data["data"] if m.get("id") == MODEL]}, headers={"Cache-Control": "no-store"})
    except (httpx.HTTPError, ValueError, KeyError, TypeError):
        return error(502, "Local model unavailable")

@router.post("/v1/chat/completions")
async def chat(request: Request):
    auth = authorize(request)
    if not auth:
        return error(401, "Unauthorized")
    if request.url.query or request.headers.get("transfer-encoding"):
        return error(400, "Invalid request")
    if request.headers.get("content-type", "").split(";")[0].strip().lower() != "application/json":
        return error(415, "JSON required")
    try:
        size = int(request.headers.get("content-length", "0"))
        if not 0 < size <= MAX_BODY:
            return error(413, "Request too large or empty")
        raw = bytearray()
        async for chunk in request.stream():
            raw.extend(chunk)
            if len(raw) > MAX_BODY:
                return error(413, "Request too large")
        if len(raw) != size:
            return error(400, "Invalid length")
        body = validate(json.loads(raw))
    except (ValueError, TypeError, UnicodeError):
        return error(400, "Invalid chat request")
    if SLOT.locked():
        return error(429, "Model busy")
    await SLOT.acquire()
    c = None
    r = None
    handed_off = False
    try:
        c = client()
        req = c.build_request("POST", "/v1/chat/completions", json=body, headers={"Authorization": auth, "Accept": "text/event-stream"})
        r = await c.send(req, stream=True)
        if r.status_code != 200:
            return upstream_error(r.status_code)
        if not r.headers.get("content-type", "").lower().startswith("text/event-stream"):
            return error(502, "Expected event stream")
        async def stream():
            try:
                async for chunk in r.aiter_bytes():
                    yield chunk
            finally:
                try:
                    await r.aclose()
                    await c.aclose()
                finally:
                    SLOT.release()
        response = StreamingResponse(stream(), media_type="text/event-stream", headers={"Cache-Control": "no-store, no-transform", "X-Accel-Buffering": "no"})
        handed_off = True
        return response
    except httpx.HTTPError:
        return error(502, "Local model unavailable")
    finally:
        if not handed_off:
            try:
                if r is not None:
                    await r.aclose()
                if c is not None:
                    await c.aclose()
            finally:
                SLOT.release()
