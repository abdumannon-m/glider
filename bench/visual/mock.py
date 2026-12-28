"""Scripted vision answers, strictly a transport and execution test. No chess search or evaluation."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import subprocess
import sys
import threading

moves = [([5, 7], [5, 5]), ([7, 8], [6, 6]), ([6, 8], [2, 4]),
         ([2, 4], [1, 5]), ([4, 7], [4, 6]), ([3, 7], [3, 6])]
calls = []


class Stub(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert self.path == "/responses" and body["store"] is False
        parts = body["input"][0]["content"]
        state = json.loads(parts[0]["text"])
        i = len(calls)
        images = [part["image_url"] for part in parts if part["type"] == "input_image"]
        assert len(images) == min(3, i+1) and all(url.startswith("data:image/jpeg;base64,") for url in images)
        assert state["goal"] == "play chess here"
        rules = body["instructions"]
        assert ("First identify" in rules) == (i == 0)
        assert ("ALREADY locked" in rules) == (i > 0)
        if i > 0:
            assert ("MUST be assessed" in rules) == (state["pendingInput"] != "none")
        # Test named squares in memory. The native fixture exercises the grid fallback.
        named = len(sys.argv) == 2
        step = dict(effect="none", summary="Observe practice position", risky=False)
        if i == 0:
            step.update(action="locate", surface=dict(columns=8, rows=8, corners=[100,100,900,100,900,900,100,900]))
            if named:
                step["bottom"] = "white"
        elif i % 2 == 0:
            assert state["pendingInput"].startswith("drag")
            start, end = moves[i//2-1]
            assert start in state["changedCells"] and end in state["changedCells"], state
            step.update(action="wait", effect="applied")
        elif i == 13:
            assert state["confirmedInputs"] == 6 and len(state["recent"]) == 6
            step.update(action="done", summary="Practice sequence complete")
        else:
            assert state["pendingInput"] == "none"
            if i > 1:
                assert len(state["changedCells"]) >= 2, state
            start, end = moves[i//2]
            if named:
                assert "Use algebraic square names" in rules
                def square(cell):
                    return "abcdefgh"[cell[0]-1] + str(9-cell[1])
                step.update(action="drag", source=square(start), destination=square(end))
            else:
                step.update(action="drag", **{"from": start, "to": end})
        calls.append(i)
        payload = json.dumps({"status": "completed", "output": [{"content": [{"text": json.dumps(step)}]}]}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


with ThreadingHTTPServer(("127.0.0.1", 0), Stub) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run([sys.argv[1], str(server.server_port), *sys.argv[2:]], check=True, timeout=40)
    assert len(calls) == 14
    print("PASS 14 multimodal requests including prior images, changed cells and action history")
