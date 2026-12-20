#!/usr/bin/env bash
set -euo pipefail
adb reverse tcp:8097 tcp:8097
adb shell wm size 1280x720
adb shell wm density 213
adb shell settings put secure show_ime_with_hard_keyboard 0
adb shell settings put system accelerometer_rotation 0
adb shell input keyevent 82
adb shell am start -W -n io.github.jgcmurcia.shieldhubtv/.MainActivity
key() { adb shell input keyevent "$1"; sleep 0.35; }
read_ui() { adb shell uiautomator dump /sdcard/page.xml >/dev/null && adb exec-out cat /sdcard/page.xml > "$RUNNER_TEMP/ui.xml"; }
wait_for() {
    for attempt in {1..5}; do
        if read_ui && grep -Fq "$1" "$RUNNER_TEMP/ui.xml"; then echo "Found $1"; return; fi
        sleep 1
    done
    echo "Missing $1"
    grep -oE 'text="[^"]+"' "$RUNNER_TEMP/ui.xml" | grep -v 'text=""' | head -15 || true
    exit 1
}
wait_for "Comprobar conexión"
adb shell input text 127.0.0.1
key 20; key 23
wait_for "La huella coincide"
key 19; key 23
wait_for "Entrar"
adb shell input text viewer
key 20
adb shell input text "$DEMO_PASS"
key 20; key 20; key 23
wait_for "Ver en directo"
key 23
sleep 5
grep -Fq "Direct playback accepted without audio" "$RUNNER_TEMP/hub.log"
wait_for "Atrás para salir"
key 4
wait_for "Ver en directo"
adb shell am force-stop io.github.jgcmurcia.shieldhubtv
adb shell am start -W -n io.github.jgcmurcia.shieldhubtv/.MainActivity
wait_for "Ver en directo"
echo "Verified login, direct rendering, stop and encrypted session restoration."
