"""MOSS Live realtime backend (moss-live-1.1).

Experimental until exercised with a real MOSS API key. This is intentionally
not an OpenAIRealtimeBackend subclass: MOSS requires attach_session first,
uses action/data event envelopes, accepts raw PCM16 input, and has different
transcript and function-call events.

The first version uses conversation.item.create for still images instead of
claiming to implement MOSS's H.264/VP8/VP9 video negotiation. Audio input is
raw PCM16LE at MOSS's documented default 16 kHz; output PCM is resampled from
48 kHz to Freefall's 24 kHz client path. No audio or frame is sent before the
session and tool configuration have been acknowledged.
"""

from __future__ import annotations

import asyncio
import json
import ssl
from typing import Any, AsyncIterator, Sequence
from urllib.parse import urlencode

import certifi
from websockets.asyncio.client import connect as ws_connect
from websockets.exceptions import ConnectionClosed

from ..config import ws_proxy
from ..providers.base import ProviderError
from ..types import Frame, ToolSpec
from .base import LiveEvent, resample_pcm16

DEFAULT_BASE_URL = "https://api.mosi.cn/v1"
DEFAULT_MODEL = "moss-live-1.1"


class MossLiveBackend:
    max_fps = 0.5  # still-image context, not a negotiated video stream
    audio_rate = 16_000
    prefers_crops = False  # crop coordinates have meaning only beside a full frame

    def __init__(self, model: str = DEFAULT_MODEL, *, api_key: str | None, base_url: str = DEFAULT_BASE_URL,
                 silence_ms: int = 300, speak: bool = False, **_: Any):
        if not api_key:
            raise ProviderError("no MOSS API key (set MOSS_API_KEY)")
        self.model = model or DEFAULT_MODEL
        self.name = f"moss-live:{self.model}"
        self._key = api_key
        self.base_url = base_url.rstrip("/")
        self.silence_ms = silence_ms
        self.speak = speak
        self._ws = None
        self._cm = None
        self._lock = asyncio.Lock()
        self._pending: list[dict[str, Any] | bytes] = []
        self._input_snapshot = ""
        self._output_snapshot = ""
        self._mic_on = False
        self.session_id: str | None = None
        self.frames_sent = 0

    def url(self) -> str:
        base = self.base_url.replace("https://", "wss://", 1)
        if base == self.base_url:
            base = self.base_url.replace("http://", "ws://", 1)  # loopback tests / local gateways
        return base + "/realtime?" + urlencode({"model": self.model})

    @staticmethod
    def _kind(event: dict[str, Any]) -> str:
        return str(event.get("action") or event.get("type") or "")

    @staticmethod
    def _data(event: dict[str, Any]) -> dict[str, Any]:
        data = event.get("data")
        return data if isinstance(data, dict) else event

    async def _send(self, payload: dict[str, Any]) -> None:
        if self._ws is None:
            raise ProviderError("MOSS Live WebSocket is not connected")
        async with self._lock:
            await self._ws.send(json.dumps(payload, ensure_ascii=False))

    async def _recv(self) -> dict[str, Any] | bytes:
        if self._ws is None:
            raise ProviderError("MOSS Live WebSocket is not connected")
        raw = await self._ws.recv()
        if isinstance(raw, bytes):
            return raw
        try:
            event = json.loads(raw)
        except ValueError:
            raise ProviderError("MOSS Live returned a non-JSON event") from None
        if not isinstance(event, dict):
            raise ProviderError("MOSS Live returned a non-object event")
        return event

    @staticmethod
    def _error(event: dict[str, Any]) -> str:
        data = event.get("data")
        if isinstance(data, dict):
            err = data.get("error") or data.get("message") or data.get("code")
            if isinstance(err, dict):
                return str(err.get("code") or err.get("message") or "error")
            if err:
                return str(err)
        err = event.get("error") or event.get("message") or event.get("code")
        return str(err if isinstance(err, str) else "error")

    async def _wait_for(self, action: str) -> dict[str, Any]:
        async with asyncio.timeout(20):
            while True:
                event = await self._recv()
                kind = self._kind(event)
                if kind == action:
                    data = self._data(event)
                    if data.get("error"):
                        raise ProviderError(f"MOSS Live {action} failed: {self._error(event)}")
                    return event
                if kind == "error":
                    raise ProviderError(f"MOSS Live while waiting for {action}: {self._error(event)}")
                self._pending.append(event)

    async def connect(self, system: str, tools: Sequence[ToolSpec]) -> None:
        url = self.url()
        self._cm = ws_connect(
            url,
            ssl=ssl.create_default_context(cafile=certifi.where()) if url.startswith("wss://") else None,
            additional_headers={"Authorization": f"Bearer {self._key}"},
            max_size=16 << 20,
            proxy=ws_proxy(url),
        )
        try:
            self._ws = await self._cm.__aenter__()
            # MOSS requires this before session.update or any media input.
            await self._send({"action": "attach_session", "session_id": None})
            attached = await self._wait_for("session_attached")
            self.session_id = self._data(attached).get("session_id")
            system += "\nMOSS adapter: screen updates arrive as still images, not as a negotiated video stream."
            await self._send({
                "action": "session.update",
                "session": {
                    "persona": {"prompt": system},
                    "tools": [
                        {
                            "type": "function",
                            "name": t.name,
                            "description": t.description,
                            "parameters": t.parameters,
                            # Freefall's safety gate is synchronous. MOSS's
                            # async tools require different lifecycle handling.
                            "execution_mode": "sync",
                        }
                        for t in tools
                    ],
                },
            })
            await self._wait_for("session_updated")
        except Exception:
            await self.close()
            raise

    async def send_audio(self, pcm: bytes, rate: int) -> None:
        if self._ws is None:
            raise ProviderError("MOSS Live WebSocket is not connected")
        raw = resample_pcm16(pcm, rate, self.audio_rate)
        if not self._mic_on:
            await self._send({"action": "mic_state", "enabled": True})
            self._mic_on = True
        async with self._lock:
            await self._ws.send(raw)  # voice-only PCM needs no JSON or WAV header

    async def send_frame(self, frame: Frame, note: str = "") -> bool:
        content: list[dict[str, Any]] = []
        if note:
            content.append({"type": "input_text", "text": note})
        content.append({"type": "input_image", "image_url": f"data:{frame.mime};base64,{frame.b64()}"})
        await self._send({
            "action": "conversation.item.create",
            "item": {"type": "message", "role": "user", "content": content},
        })
        self.frames_sent += 1
        return True

    async def send_text(self, text: str) -> None:
        await self._send({
            "action": "conversation.item.create",
            "item": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": text}]},
        })
        await self._send({"action": "response.create"})

    async def send_tool_result(self, call_id: str, name: str, result: dict) -> None:
        await self._send({
            "action": "conversation.item.create",
            "item": {"type": "function_call_output", "call_id": call_id, "output": json.dumps(result)},
        })
        await self._send({"action": "response.create", "response": {"call_ids": [call_id]}})

    @staticmethod
    def _delta(snapshot: str, previous: str) -> tuple[str, str]:
        if previous and snapshot.startswith(previous):
            return snapshot, snapshot[len(previous):]
        return snapshot, snapshot if not previous else ""

    async def events(self) -> AsyncIterator[LiveEvent]:
        while True:
            try:
                event = self._pending.pop(0) if self._pending else await self._recv()
            except ConnectionClosed as exc:
                yield LiveEvent("error", text=f"MOSS Live closed ({exc.code})")
                yield LiveEvent("closed")
                return
            if isinstance(event, bytes):
                if self.speak and event:
                    # MOSS's default downstream PCM is 48 kHz; Freefall's
                    # client audio path is 24 kHz.
                    yield LiveEvent("audio_out", audio=resample_pcm16(event, 48_000, 24_000))
                continue
            kind = self._kind(event)
            data = self._data(event)
            text = str(data.get("text") or data.get("transcript") or "")
            if kind == "input.transcript.updated":
                self._input_snapshot, delta = self._delta(text, self._input_snapshot)
                if delta:
                    yield LiveEvent("transcript_in", text=delta)
            elif kind in {"input.transcript.done", "input.transcript.revised"}:
                self._input_snapshot = text
                yield LiveEvent("transcript_in", text=text, final=True)
            elif kind == "output.transcript.updated":
                self._output_snapshot, delta = self._delta(text, self._output_snapshot)
                if delta:
                    yield LiveEvent("transcript_out", text=delta)
            elif kind == "output.transcript.done":
                if text and not self._output_snapshot:
                    yield LiveEvent("transcript_out", text=text)
                self._output_snapshot = ""
            elif kind == "response.created":
                self._output_snapshot = ""
            elif kind == "response.function_call_arguments.done":
                raw = data.get("arguments") or "{}"
                try:
                    args = json.loads(raw) if isinstance(raw, str) else raw
                except ValueError:
                    args = {"_raw": raw}
                yield LiveEvent(
                    "tool_call",
                    call_id=str(data.get("call_id") or ""),
                    name=str(data.get("name") or ""),
                    args=args if isinstance(args, dict) else {"value": args},
                )
            elif kind == "input.speech.started":
                self._input_snapshot = ""
                yield LiveEvent("activity", active=True)
            elif kind == "input.speech.stopped":
                yield LiveEvent("activity", active=False)
            elif kind == "response.function_call.cancel_requested":
                yield LiveEvent("tool_cancel", args={"ids": [str(data.get("call_id") or "")]})
            elif kind in {"response.interrupted", "response.audio.stop"}:
                self._output_snapshot = ""
                yield LiveEvent("interrupted")
            elif kind in {"response.ended", "response.done"}:
                self._output_snapshot = ""
                yield LiveEvent("turn_complete")
            elif kind == "session.closed":
                yield LiveEvent("closed")
                return
            elif kind == "error":
                yield LiveEvent("error", text=self._error(event))

    async def close(self) -> None:
        ws, cm = self._ws, self._cm
        self._ws, self._cm = None, None
        if ws is not None:
            try:
                async with self._lock:
                    await ws.send(json.dumps({"action": "session.close"}))
                # The loops are stopped before LiveAgent calls close, so this
                # read cannot race the public events() iterator.
                async with asyncio.timeout(5):
                    while True:
                        raw = await ws.recv()
                        if isinstance(raw, bytes):
                            continue
                        try:
                            event = json.loads(raw)
                        except ValueError:
                            continue
                        if isinstance(event, dict) and self._kind(event) == "session.closed":
                            break
            except Exception:
                pass
        if cm is not None:
            try:
                await cm.__aexit__(None, None, None)
            except Exception:
                pass


def create(model: str, config, **kw) -> MossLiveBackend:
    return MossLiveBackend(
        model or DEFAULT_MODEL,
        api_key=config.api_key("moss"),
        base_url=config.base_url("moss") or DEFAULT_BASE_URL,
        **kw,
    )
