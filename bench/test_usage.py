"""Offline tests. No key, network, audio or desktop interaction."""
import asyncio
import json
import sys
import types
from unittest.mock import patch
import run


class FakeSocket:
    def __init__(self,events): self.events = events
    async def __aenter__(self): return self
    async def __aexit__(self,*args): pass
    async def send(self,data): json.loads(data)
    async def recv(self): return json.dumps(self.events.pop(0))


def test_usage():
    for status,calls,raw,accept in [
        ("completed",1,'{"x":1}',True),
        ("completed",2,'{"x":1}',False),
        ("completed",0,'',False),
        ("cancelled",1,'{"x":1}',False),
        ("completed",1,'[',False),
    ]:
        events = [dict(type="session.updated")]
        events += [dict(type="response.function_call_arguments.done",name="click",arguments=raw)]*calls
        events += [dict(type="response.done",response=dict(status=status,usage=dict(input_tokens=23)))]
        mod = types.SimpleNamespace(connect=lambda *args,**kwargs:FakeSocket(events))
        with patch.dict(sys.modules, {"websockets":mod}):
            name,args,dt,meta = asyncio.run(run._openai_once(dict(say="test"),b"dummy",
                                     run.CONFIGS["gpt-realtime-2.1-mini"],"dummy"))
        assert meta["usage"]==dict(input_tokens=23) and meta["calls"]==calls and not events and meta["done_sec"]>=dt
        assert (name=="click" and args=={"x":1}) if accept else name is None
    for name,expected in [("gpt-realtime-2.1",0.00576),("gpt-realtime-2.1-mini",0.0018)]:
        amount = run.cost_usd(name,{"input_tokens":100,"output_tokens":40,
                   "input_token_details":{"audio_tokens":100},"output_token_details":{"audio_tokens":40}})
        assert abs(amount-expected)<1e-10
    assert run.cost_usd("gpt-6-luna",{"input_tokens":500,"output_tokens":30})==0.000065
    assert run.cost_usd("gpt-6.1-terra",None) is None


if __name__ == "__main__":
    test_usage()
    print("Event and cost checks OK")
