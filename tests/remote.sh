#!/usr/bin/env bash
set -euo pipefail
adb reverse tcp:8097 tcp:8097
adb shell wm size 1280x720
adb shell wm density 213
adb shell settings put secure show_ime_with_hard_keyboard 0
adb shell settings delete secure autofill_service
adb shell settings put system accelerometer_rotation 0
adb shell input keyevent 82
adb shell am start -W -n io.github.jgcmurcia.shieldhubtv/.MainActivity
key() { adb shell input keyevent "$1"; sleep 0.35; }
read_ui() { adb shell uiautomator dump /sdcard/page.xml >/dev/null && adb exec-out cat /sdcard/page.xml > "$RUNNER_TEMP/ui.xml"; }
diagnose() {
    python3 - "$RUNNER_TEMP/ui.xml" <<'PYTHON'
import sys
import xml.etree.ElementTree as ET
for v in ET.parse(sys.argv[1]).iter("node"):
    if v.get("class") in {"android.widget.Button","android.widget.TextView"}:
        print("*" if v.get("focused")=="true" else "-",v.get("text","")[:140])
PYTHON
}
wait_for() {
    for attempt in {1..5}; do
        if read_ui && grep -Fq "$1" "$RUNNER_TEMP/ui.xml"; then echo "Found $1"; return; fi
        sleep 1
    done
    echo "Missing $1"
    diagnose
    exit 1
}
# Use accessibility IDs only. Neither passwords nor editable text go to logs.
focus_id() {
    local target="$1" current
    for attempt in {1..5}; do
        read_ui
        current=$(python3 - "$RUNNER_TEMP/ui.xml" <<'PYTHON'
import sys
import xml.etree.ElementTree as ET
root=ET.parse(sys.argv[1])
print(next((v.get("resource-id","").split("/")[-1] for v in root.iter("node") if v.get("focused")=="true"), ""))
PYTHON
)
        echo "Focus: $current (seeking $target)"
        if [[ "$current" == "$target" ]]; then return 0; fi
        case "$target:$current" in
            watch:*|username:*|password:otp|password:submit|password:change_server|submit:change_server) key 19 ;;
            *) key 20 ;;
        esac
    done
    echo "Missing focus on $target"
    exit 1
}
wait_for "Comprobar conexión"
adb shell input text 127.0.0.1
key 20; key 23
wait_for "La huella coincide"
key 19; key 23
wait_for "Entrar"
focus_id username
adb shell input text viewer
focus_id password
adb shell input text "$DEMO_PASS"
focus_id submit
key 23
wait_for "Listo para ver"
focus_id watch
key 23
wait_for "Atrás para salir"
grep -Fq "Direct playback accepted without audio" "$RUNNER_TEMP/hub.log"
key 4
wait_for "Motor preferido"
adb shell am force-stop io.github.jgcmurcia.shieldhubtv
adb shell am start -W -n io.github.jgcmurcia.shieldhubtv/.MainActivity
wait_for "Listo para ver"
echo "Verified login, direct rendering, stop and encrypted session restoration."
