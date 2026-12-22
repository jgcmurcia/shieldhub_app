#!/usr/bin/env bash
set -euo pipefail
export SDK_VERSION="$(xcrun --sdk iphonesimulator --show-sdk-version)"
udid=$(xcrun simctl list devices available -j | python3 -c '
import sys,os,json
version = os.environ["SDK_VERSION"]
candidates=[]
for runtime,devices in json.load(sys.stdin)["devices"].items():
    if "iOS-" not in runtime: continue
    release=runtime.split("iOS-")[1].replace("-", ".")
    major=int(release.split(".")[0])
    if not 18 <= major <= int(version.split(".")[0]): continue
    for device in devices:
        if not device["name"].startswith("iPhone"):continue
        choice=(release==version, major, device["name"]=="iPhone 16 Pro", device["name"].endswith(" Pro"))
        candidates.append((choice,release,device))
if not candidates:sys.exit("No matching iOS runtime installed")
_,release,item=max(candidates,key=lambda x:x[0])
print(item["name"],"iOS",release,file=sys.stderr)
print(item["udid"])')
echo "$udid" > "$RUNNER_TEMP/phone-id"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b
