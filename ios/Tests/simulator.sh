#!/usr/bin/env bash
set -euo pipefail
udid="$(cat "$RUNNER_TEMP/phone-id")"
ssl="$(brew --prefix openssl@3)/bin/openssl"
"$ssl" req -x509 -newkey rsa:2048 -nodes -days 2 -subj '/CN=CI Local CA' -addext 'basicConstraints=critical,CA:TRUE' -keyout "$RUNNER_TEMP/ca.key" -out "$RUNNER_TEMP/ca.crt" 2>/dev/null
"$ssl" req -new -newkey rsa:2048 -nodes -subj '/CN=127.0.0.1' -keyout "$RUNNER_TEMP/server.key" -out "$RUNNER_TEMP/server.csr" 2>/dev/null
printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=IP:127.0.0.1\n' > "$RUNNER_TEMP/ext"
"$ssl" x509 -req -in "$RUNNER_TEMP/server.csr" -CA "$RUNNER_TEMP/ca.crt" -CAkey "$RUNNER_TEMP/ca.key" -CAcreateserial -days 1 -sha256 -extfile "$RUNNER_TEMP/ext" -out "$RUNNER_TEMP/server.crt"
xcrun simctl keychain "$udid" add-root-cert "$RUNNER_TEMP/ca.crt"
export DEMO_PASS="$("$ssl" rand -hex 18)"
echo "::add-mask::$DEMO_PASS"
PYTHONPATH="$PWD/server" python3 -u ios/Tests/gateway.py > "$RUNNER_TEMP/gateway.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true; tail -35 "$RUNNER_TEMP/gateway.log"' EXIT
for i in {1..150}; do
    if grep -q '^Ready' "$RUNNER_TEMP/gateway.log"; then break; fi
    if ! kill -0 "$server" 2>/dev/null; then echo "Test server exited during startup"; exit 1; fi
    sleep 1
done
if ! grep -q '^Ready' "$RUNNER_TEMP/gateway.log"; then echo "Test server startup timed out"; exit 1; fi
echo "HTTPS gateway ready after $i checks"
bundle=io.github.jgcmurcia.shieldhub.ios
xcrun simctl install "$udid" "$RUNNER_TEMP/build/Build/Products/Debug-iphonesimulator/ShieldHub.app"
dir="$(xcrun simctl get_app_container "$udid" "$bundle" data)"
SIMCTL_CHILD_HUB_TEST_PASS="$DEMO_PASS" xcrun simctl launch "$udid" "$bundle" --integration
mkdir -p "$RUNNER_TEMP/proof"
last=""
for i in {1..240}; do
    status="$(cat "$dir/Documents/test.txt" 2>/dev/null || true)"
    if [[ -n "$status" && "$status" != "$last" ]]; then
        last="$status"
        echo "$status"
        case "$status" in
            PASS) grep -q "Mock Shield received OK" "$RUNNER_TEMP/gateway.log"; exit 0 ;;
            FAIL*) exit 1 ;;
            login|direct-ready|hls-ready|remote-ready)
                sleep 2
                xcrun simctl io "$udid" screenshot "$RUNNER_TEMP/proof/$status.png"
                touch "$dir/Documents/$status.captured"
                ;;
        esac
    fi
    sleep 1
done
echo 'Simulator timeout'
xcrun simctl io "$udid" screenshot "$RUNNER_TEMP/proof/timeout.png" || true
python3 - <<'DEBUG'
import json,pathlib
for f in (pathlib.Path.home()/"Library/Logs/DiagnosticReports").glob("ShieldHub*.ips"):
    try:
        log=json.loads(f.read_text().split("\n",1)[1])
        print(log.get("exception",{}).get("type"))
        for t in log.get("threads",[]):
            if t.get("triggered"):
                print([x.get("symbol") for x in t.get("frames",[])[:15]])
    except Exception: pass
DEBUG
exit 1
