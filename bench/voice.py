"""Voice test: how long until the first sound of a short reply, ElevenLabs Flash vs OpenAI's live model.

    python voice.py         # 6 short lines each; skips a provider whose key is missing
"""
import asyncio
import json
import statistics
import time

import httpx

from run import secret

LINES = ["Opening your drafts.", "Done, it's saved.", "Turning on Night Shift now.",
         "I found invoice 1034.", "Should I send it?", "Okay, stopping."]


def elevenlabs(key):
    with httpx.Client(timeout=30, headers={"xi-api-key": key}) as c:
        voices = c.get("https://api.elevenlabs.io/v1/voices").raise_for_status().json()["voices"]
        vid = voices[0]["voice_id"]
        out = []
        for text in LINES:
            t0 = time.perf_counter()
            with c.stream("POST", f"https://api.elevenlabs.io/v1/text-to-speech/{vid}/stream",
                          json={"text": text, "model_id": "eleven_flash_v2_5"}) as r:
                r.raise_for_status()
                for chunk in r.iter_bytes():
                    if chunk:
                        out.append(time.perf_counter() - t0)
                        break
        return out


async def openai(key, model="gpt-realtime-2.1"):
    import websockets
    out = []
    async with websockets.connect(f"wss://api.openai.com/v1/realtime?model={model}",
                                  additional_headers={"Authorization": f"Bearer {key}"}) as ws:
        await ws.send(json.dumps({"type": "session.update", "session": {
            "type": "realtime", "output_modalities": ["audio"], "instructions": "Repeat the given line exactly.",
            "audio": {"input": {"turn_detection": None}, "output": {"voice": "marin"}}}}))
        while json.loads(await ws.recv())["type"] != "session.updated":
            pass
        for text in LINES:
            t0, first = time.perf_counter(), None
            await ws.send(json.dumps({"type": "conversation.item.create", "item": {
                "type": "message", "role": "user", "content": [{"type": "input_text", "text": f"Say: {text}"}]}}))
            await ws.send(json.dumps({"type": "response.create"}))
            while True:
                ev = json.loads(await asyncio.wait_for(ws.recv(), 30))
                if ev["type"] == "response.output_audio.delta" and first is None:
                    first = time.perf_counter() - t0
                if ev["type"] == "response.done":
                    break
                if ev["type"] == "error":
                    raise RuntimeError(ev["error"].get("message"))
            out.append(first)
    return out


def show(name, xs):
    xs = [x for x in xs if x is not None]
    print(f"{name:28} median {statistics.median(xs):.2f} s   max {max(xs):.2f} s   ({len(xs)} lines)")


if __name__ == "__main__":
    if k := secret("elevenlabs"):
        show("ElevenLabs Flash v2.5", elevenlabs(k))
    else:
        print("skipping ElevenLabs: no key")
    if k := secret("openai"):
        show("OpenAI gpt-realtime-2.1", asyncio.run(openai(k)))
    else:
        print("skipping OpenAI: no key")
