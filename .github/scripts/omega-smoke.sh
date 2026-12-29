#!/usr/bin/env bash
# Installs the Omega Aim APK, launches it, turns the phone to landscape and back, kills the process, and records what the
# window list and the service list say at each step. Written for the omega package, not for AimBuddy.
set -u
PKG=com.omega.aim
ACT=$PKG/com.omega.aim.MainActivity
OUT=${OUT:-artifacts}
mkdir -p "$OUT"
LOG="$OUT/timeline.txt"
say() { echo "$*" | tee -a "$LOG"; }
shot() { adb exec-out screencap -p > "$OUT/$1.png" 2>/dev/null; say "shot $1 $(stat -c%s "$OUT/$1.png" 2>/dev/null) bytes"; }

say "boot_completed=$(adb shell getprop sys.boot_completed | tr -d '\r')"
APK_URL="${APK_URL:-}"
say "apk=$APK_URL"
curl -sL "$APK_URL" -o "$OUT/app.apk" || { say "download failed"; exit 1; }
say "apk size $(stat -c%s "$OUT/app.apk") sha256 $(sha256sum "$OUT/app.apk" | cut -d' ' -f1)"
adb install -r -g "$OUT/app.apk" 2>&1 | tail -2 | tee -a "$LOG"
adb shell pm list packages | grep -q "$PKG" && say "installed" || say "not installed"

adb shell am start -n "$ACT" > /dev/null 2>&1
sleep 6
say "resumed=$(adb shell dumpsys activity activities | grep -m1 topResumedActivity | tr -d '\r')"
shot 01-portrait
say "crash buffer: $(adb logcat -d -b crash | tail -5 | tr -d '\r' | tr '\n' '|' | cut -c1-300)"

adb shell settings put system accelerometer_rotation 0 > /dev/null 2>&1
adb shell settings put system user_rotation 1 > /dev/null 2>&1
sleep 4
say "landscape size=$(adb shell wm size | tr -d '\r')"
shot 02-landscape
adb shell settings put system user_rotation 0 > /dev/null 2>&1
sleep 3
shot 03-portrait-again

say "service before kill: $(adb shell dumpsys activity services $PKG 2>/dev/null | grep -m2 -i 'ServiceRecord\|omega' | tr -d '\r' | tr '\n' '|' | cut -c1-300)"
adb shell am kill "$PKG" > /dev/null 2>&1
sleep 6
say "service after kill: $(adb shell dumpsys activity services $PKG 2>/dev/null | grep -m2 -i 'ServiceRecord\|omega' | tr -d '\r' | tr '\n' '|' | cut -c1-300)"
shot 04-after-kill
say "windows: $(adb shell dumpsys window windows 2>/dev/null | grep -i 'omega' | grep -i 'Window{' | tr -d '\r' | tr '\n' '|' | cut -c1-400)"
say "done"
