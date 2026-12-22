"""Loopback-only integration with Shield Hub 0.4.0. No device connection."""
import os
import pathlib
import runpy
import app
import multi

here = pathlib.Path(os.environ["RUNNER_TEMP"])
app.ROOT = here / "live"
original_init = multi.MultiHub.__init__
def init(hub, *args, **kwargs):
    original_init(hub, *args, **kwargs)
    hub.generation = "1234567890abcdef"
    hub.generation_config = ("1080-60", "off")
    hub.state = "live"
    hub.connect = lambda: False
    hub.android_audio.probe = lambda _: 30

multi.MultiHub.__init__ = init
# Reuse the Android test's synthetic producer with real auth, leases and revocation.
runpy.run_path("tests/gateway.py", run_name="__main__")
