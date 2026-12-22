#!/usr/bin/env bash
set -euo pipefail
udid=$(xcrun simctl list devices available -j | python3 -c '
import sys,json
d=json.load(sys.stdin)["devices"]
candidates=[(int(runtime.split("iOS-")[1].split("-")[0]), item) for runtime,items in d.items() if "iOS-" in runtime for item in items if item["name"].startswith("iPhone")]
if not candidates:sys.exit("No iOS simulator installed")
print(max(candidates,key=lambda x:(x[0],x[1]["name"].endswith(" Pro")))[1]["udid"])')
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b
ssl="$(brew --prefix openssl@3)/bin/openssl"
"$ssl" req -x509 -newkey rsa:2048 -nodes -days 2 -subj '/CN=CI Local CA' -addext 'basicConstraints=critical,CA:TRUE' -keyout "$RUNNER_TEMP/ca.key" -out "$RUNNER_TEMP/ca.crt" 2>/dev/null
"$ssl" req -new -newkey rsa:2048 -nodes -subj '/CN=127.0.0.1' -keyout "$RUNNER_TEMP/server.key" -out "$RUNNER_TEMP/server.csr" 2>/dev/null
printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=IP:127.0.0.1\n' > "$RUNNER_TEMP/ext"
"$ssl" x509 -req -in "$RUNNER_TEMP/server.csr" -CA "$RUNNER_TEMP/ca.crt" -CAkey "$RUNNER_TEMP/ca.key" -CAcreateserial -days 1 -sha256 -extfile "$RUNNER_TEMP/ext" -out "$RUNNER_TEMP/server.crt"
xcrun simctl keychain "$udid" add-root-cert "$RUNNER_TEMP/ca.crt"
export DEMO_PASS="$("$ssl" rand -hex 18)"
echo "::add-mask::$DEMO_PASS"
PYTHONPATH="$PWD/server" python3 ios/Tests/gateway.py > "$RUNNER_TEMP/gateway.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true; tail -35 "$RUNNER_TEMP/gateway.log"' EXIT
for i in {1..20}; do grep -q '^Ready' "$RUNNER_TEMP/gateway.log" && break; sleep 1; done
grep -q '^Ready' "$RUNNER_TEMP/gateway.log"
bundle=io.github.jgcmurcia.shieldhub.ios
xcrun simctl install "$udid" "$RUNNER_TEMP/build/Build/Products/Debug-iphonesimulator/ShieldHub.app"
dir="$(xcrun simctl get_app_container "$udid" "$bundle" data)"
SIMCTL_CHILD_HUB_TEST_PASS="$DEMO_PASS" xcrun simctl launch "$udid" "$bundle" --integration
mkdir -p "$RUNNER_TEMP/proof"
last=""
for i in {1..160}; do
    status="$(cat "$dir/Documents/test.txt" 2>/dev/null || true)"
    if [[ -n "$status" && "$status" != "$last" ]]; then
        last="$status"
        echo "$status"
        case "$status" in
            PASS) exit 0 ;;
            FAIL*) exit 1 ;;
            login|direct-ready|hls-ready) sleep 1; xcrun simctl io "$udid" screenshot "$RUNNER_TEMP/proof/$status.png" ;;
        esac
    fi
    sleep 1
done
echo 'Simulator timeout'
exit 1
