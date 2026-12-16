"""Offline protocol tests for the MOSS Live adapter; no network is used."""

import json
import unittest
from unittest.mock import patch

from freefall.live import make_backend
from freefall.live.moss import MossLiveBackend
from freefall.providers.base import ProviderError
from freefall.types import Frame, ToolSpec


class FakeWebSocket:
    def __init__(self, incoming=None):
        self.incoming = list(incoming or [])
        self.sent = []

    async def send(self, value):
        self.sent.append(json.loads(value) if isinstance(value, str) else value)

    async def recv(self):
        if not self.incoming:
            raise AssertionError("no fake event queued")
        value = self.incoming.pop(0)
        return json.dumps(value) if isinstance(value, dict) else value


class FakeConnection:
    def __init__(self, ws):
        self.ws = ws
        self.closed = False

    async def __aenter__(self):
        return self.ws

    async def __aexit__(self, *args):
        self.closed = True


class FakeConfig:
    def api_key(self, vendor):
        return "synthetic-moss-key" if vendor == "moss" else None

    def base_url(self, vendor):
        return "https://api.mosi.cn/v1" if vendor == "moss" else ""


class MossLiveTests(unittest.IsolatedAsyncioTestCase):
    async def test_handshake_audio_image_tools_and_events(self):
        ws = FakeWebSocket([
            {"action": "session_attached", "data": {"session_id": "s1"}},
            {"action": "session_updated", "data": {"error": None}},
        ])
        cm = FakeConnection(ws)
        backend = MossLiveBackend(api_key="synthetic", speak=True)
        with patch("freefall.live.moss.ws_connect", return_value=cm) as connect:
            await backend.connect("system", [ToolSpec("act", "Act", {"type": "object"})])
        self.assertEqual(ws.sent[0]["action"], "attach_session")
        self.assertEqual(ws.sent[1]["action"], "session.update")
        self.assertEqual(ws.sent[1]["session"]["tools"][0]["name"], "act")
        self.assertEqual(backend.session_id, "s1")
        self.assertEqual(connect.call_args.kwargs["additional_headers"], {"Authorization": "Bearer synthetic"})
        self.assertNotIn("attach_session", ws.sent[1]["action"])

        pcm = b"\x00\x00" * 4800  # 0.2 s at 24 kHz
        await backend.send_audio(pcm, 24_000)
        self.assertEqual(ws.sent[-2], {"action": "mic_state", "enabled": True})
        self.assertEqual(ws.sent[-1], b"\x00\x00" * 3200)  # raw PCM at 16 kHz

        frame = Frame(b"jpeg", 100, 80, 0)
        await backend.send_frame(frame, "latest")
        image = ws.sent[-1]
        self.assertEqual(image["action"], "conversation.item.create")
        self.assertEqual(image["item"]["content"][1]["image_url"], frame.data_url())

        ws.incoming.extend([
            {"action": "input.transcript.updated", "data": {"text": "你"}},
            {"action": "input.transcript.updated", "data": {"text": "你好"}},
            {"action": "input.transcript.done", "data": {"text": "你好"}},
            {"action": "output.transcript.updated", "data": {"text": "好"}},
            {"action": "response.function_call_arguments.done", "data": {
                "call_id": "c1", "name": "act", "arguments": '{"lines":["click 1 2"]}'
            }},
            {"action": "response.function_call.cancel_requested", "data": {"call_id": "c1"}},
            b"\x00\x00" * 960,  # 48 kHz output -> 24 kHz client
            {"action": "response.ended", "data": {}},
        ])
        events = backend.events()
        self.assertEqual((await events.__anext__()).text, "你")
        self.assertEqual((await events.__anext__()).text, "好")
        self.assertTrue((await events.__anext__()).final)
        self.assertEqual((await events.__anext__()).text, "好")
        call = await events.__anext__()
        self.assertEqual((call.kind, call.call_id, call.name), ("tool_call", "c1", "act"))
        self.assertEqual(call.args["lines"], ["click 1 2"])
        cancel = await events.__anext__()
        self.assertEqual((cancel.kind, cancel.args["ids"]), ("tool_cancel", ["c1"]))
        audio = await events.__anext__()
        self.assertEqual(audio.kind, "audio_out")
        self.assertEqual(len(audio.audio), 960)  # 480 samples at 24 kHz
        self.assertEqual((await events.__anext__()).kind, "turn_complete")

        await backend.send_tool_result("c1", "act", {"ok": True})
        result = ws.sent[-1]
        self.assertEqual(result["action"], "response.create")
        self.assertEqual(result["response"]["call_ids"], ["c1"])

        ws.incoming.append({"action": "session.closed", "data": {"usage": {}}})
        await backend.close()
        self.assertEqual(ws.sent[-1], {"action": "session.close"})
        self.assertTrue(cm.closed)

    async def test_missing_key_fails_before_network(self):
        with self.assertRaises(ProviderError):
            MossLiveBackend(api_key=None)

    async def test_configuration_error_is_not_silently_accepted(self):
        ws = FakeWebSocket([
            {"action": "session_attached", "data": {}},
            {"action": "session_updated", "data": {"error": {"code": "bad_tools"}}},
        ])
        backend = MossLiveBackend(api_key="synthetic")
        with patch("freefall.live.moss.ws_connect", return_value=FakeConnection(ws)):
            with self.assertRaisesRegex(ProviderError, "bad_tools"):
                await backend.connect("system", [])

    def test_factory_uses_moss_key_and_default_model(self):
        backend = make_backend("moss-live:moss-live-1.1", FakeConfig())
        self.assertEqual(backend.name, "moss-live:moss-live-1.1")
        self.assertEqual(backend.url(), "wss://api.mosi.cn/v1/realtime?model=moss-live-1.1")


if __name__ == "__main__":
    unittest.main()
