"""Loopback-only integration with Shield Hub 0.4.0. No device connection."""
import os
import pathlib
import runpy
import app
import accounts
from types import SimpleNamespace
import multi

here = pathlib.Path(os.environ["RUNNER_TEMP"])
app.ROOT = here / "live"
create_user = accounts.Store.create_user
def test_accounts(store, owner, name, password, role):
    # The disposable owner only provisions two independent test accounts.
    result = create_user(store, owner, name, password, role)
    create_user(store, owner, "pilot", password, "user")
    create_user(store, owner, "guestpad", password, "user")
    store.logout(owner)
    return result

accounts.Store.create_user = test_accounts

def remote(*args, **kwargs):
    if list(args[-4:]) != ["shell", "input", "keyevent", "23"]:
        return SimpleNamespace(returncode=1)
    print("Mock Shield received OK", flush=True)
    return SimpleNamespace(returncode=0)

original_init = multi.MultiHub.__init__
def init(hub, *args, **kwargs):
    original_init(hub, *args, **kwargs)
    hub.generation = "1234567890abcdef"
    hub.generation_config = ("1080-60", "off")
    hub.state = "live"
    hub.connect = lambda: True
    hub.adb = remote
    hub.android_audio.probe = lambda _: 30

multi.MultiHub.__init__ = init
# Reuse the Android test's synthetic producer with real auth, leases and revocation.
runpy.run_path("tests/gateway.py", run_name="__main__")
