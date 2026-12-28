"""Check the actual model request payloads without credentials or external services."""
import http.server
import json
import subprocess
import sys
import threading

calls = []


class Model(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_POST(self):
        data = json.loads(self.rfile.read(int(self.headers["content-length"])))
        assert self.path == "/responses" and data["store"] is False
        content = data["input"][0]["content"]
        prompt = content[0]["text"]
        i = len(calls)
        assert ("Bluebird" in prompt) == (i in (1, 2))
        if i == 2:
            assert content[1]["image_url"].startswith("data:image/jpeg;base64,")
        calls.append(self.client_address)
        result = ["Bluebird", "Blue", "Image", "Empty"][i]
        body = json.dumps({"status": "completed", "output": [{"content": [{"text": result}]}]}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Model) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run([sys.argv[1], str(server.server_port)], check=True, timeout=12)
    assert len(calls) == 4
    print(f"PASS text, image, context restore, stability and scope reset. HTTP connections: {len(set(calls))}")
