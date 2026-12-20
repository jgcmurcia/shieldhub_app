"""Run only on CI loopback. Real 0.4.0 gateway, synthetic AVC producer."""
import os
import pathlib
import re
import secrets
import ssl
import struct
import threading
import time
from types import SimpleNamespace
import app
import accounts
import direct
import multi

here = pathlib.Path(os.environ["RUNNER_TEMP"])
store = accounts.Store(here / "test-state")
owner_secret = secrets.token_urlsafe(34)
store.bootstrap("owner", owner_secret)
owner = store.login("owner", owner_secret)
store.create_user(owner, "viewer", os.environ["DEMO_PASS"], "guest")
# The server validates a private device endpoint even for the simulated producer.
# The emulator host alias below is never contacted.
hub = multi.MultiHub("10.0.2.2:5555", "https://127.0.0.1:8097", store)

data = (here / "test.h264").read_bytes()
units = re.split(b"\x00\x00(?:\x00)?\x01", data)
csd = b"".join(b"\0\0\0\1"+u for u in units if u and (u[0]&31) in (7,8))
frame = b"".join(b"\0\0\0\1"+u for u in units if u and (u[0]&31)==5)
assert frame and csd

def start(capture):
    assert capture.mode == "off"
    capture.proc = SimpleNamespace(poll=lambda: None)
    capture.put(direct.SIZE, 0, struct.pack("!II",640,360))
    capture.put(direct.VIDEO_CONFIG, 0, csd)
    def feed():
        while not capture.stop.wait(.1):
            capture.put(direct.VIDEO_KEY, time.monotonic_ns()//1000, frame)
    threading.Thread(target=feed,daemon=True).start()
    print("Direct playback accepted without audio",flush=True)

direct.SharedCapture.start = start
direct.SharedCapture.close = lambda c: c.stop.set()
class TestHandler(multi.MultiHandler):
    def log_request(self,code="-",size="-"):
        # Only log fixed API paths. Never print headers, cookies or media URLs.
        route=self.path if self.path in {"/api/me","/api/login","/api/presence","/api/direct"} else "other"
        print(route,code,flush=True)

server=app.ThreadingHTTPServer(("127.0.0.1",8097),TestHandler)
server.hub=hub
ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(here/"server.crt",here/"server.key")
server.socket=ctx.wrap_socket(server.socket,server_side=True)
print("Ready",flush=True)
server.serve_forever()
