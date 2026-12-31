#!/usr/bin/env bash
# Drives the emulator end to end: install the app, take a model from the app's own store, start the assist, show a
# still game frame full screen, and screenshot the overlay drawing on it.
set -u
OUT=artifacts
mkdir -p "$OUT"
PKG="${PKG:-com.aimbuddy.s2}"
APK_URL="${APK_URL:?APK_URL is required}"
note() { echo "$1" | tee -a "$OUT/timeline.txt"; }
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml > "$OUT/$1.xml" 2>/dev/null; }
texts() { grep -o 'text="[^"]*"' "$OUT/$1.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-500; }
tap() { python3 - "$1" "$2" "${3:-}" <<'PY'
import re, sys, xml.etree.ElementTree as ET
path, want = sys.argv[1], sys.argv[2]
anchor = sys.argv[3] if len(sys.argv) > 3 else ''
try:
    root = ET.parse(path).getroot()
except Exception:
    sys.exit(1)
def centre(n):
    m = re.findall(r'\d+', n.get('bounds') or '')
    if len(m) == 4:
        return ((int(m[0]) + int(m[2])) // 2, (int(m[1]) + int(m[3])) // 2)
ay = None
if anchor:
    for n in root.iter('node'):
        label = ((n.get('text') or '') + ' ' + (n.get('content-desc') or '')).strip()
        if anchor.lower() in label.lower():
            c = centre(n)
            if c:
                ay = c[1]
                break
best = None
for n in root.iter('node'):
    label = ((n.get('text') or '') + ' ' + (n.get('content-desc') or '')).strip()
    if re.search(want, label, re.I):
        c = centre(n)
        if not c:
            continue
        if ay is None:
            best = c
            break
        if best is None or abs(c[1] - ay) < abs(best[1] - ay):
            best = c
if best:
    print(best[0], best[1])
    sys.exit(0)
sys.exit(1)
PY
}

# Taps away whatever covers the screen: the free-and-open-source notice, a launcher ANR dialog, a permission prompt.
# Every step that needs to press something calls this first, because one of them appearing mid-flow swallows taps.
clear_dialogs() {
  local i xy label
  for i in 1 2 3 4 5 6 7 8; do
    dump dlg
    label=$(grep -o 'text="[^"]*"' "$OUT/dlg.xml" 2>/dev/null | grep -viE 'text=""' | tr '\n' ' ' | cut -c1-200)
    xy=$(tap "$OUT/dlg.xml" '^(Wait|Close app|Got it|OK|Allow|While using the app|Only this time|Start now|Continue|انتظار|إغلاق التطبيق|حسنًا|سماح|أثناء استخدام التطبيق|هذه المرة فقط|ابدأ الآن|البدء الآن|متابعة)$')
    [ -n "${xy:-}" ] || return 0
    note "clear_dialogs round $i: tap $xy on: $label"
    adb shell input tap $xy
    sleep 3
  done
}

adb wait-for-device
for i in $(seq 1 90); do
  [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
  sleep 2
done
note "boot_completed=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
LOCALE="${LOCALE:-}"
if [ -n "$LOCALE" ]; then
  note "--- set the device language to $LOCALE"
  adb root >/dev/null 2>&1 || true
  sleep 2
  adb shell "setprop persist.sys.locale $LOCALE" 2>&1 | tee -a "$OUT/timeline.txt"
  adb shell "setprop ctl.restart zygote" >/dev/null 2>&1 || true
  for i in $(seq 1 40); do
    [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
    sleep 3
  done
  sleep 6
  note "locale now: $(adb shell getprop persist.sys.locale 2>&1 | tr -d '\r')"
fi
adb root 2>&1 | tee -a "$OUT/timeline.txt"
sleep 3; adb wait-for-device
note "adb id: $(adb shell id 2>&1 | tr -d '\r' | cut -c1-60)"
adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
adb logcat -c || true

note "--- install the app"
note "apk=$APK_URL"
curl -sSL -o "$OUT/app.apk" "$APK_URL" || note "download failed"
ls -l "$OUT/app.apk" | tee -a "$OUT/timeline.txt"
adb install -r -g "$OUT/app.apk" 2>&1 | tee "$OUT/install.txt"
note "pm path: $(adb shell pm path "$PKG" 2>&1 | tr -d '\r' | tr '\n' ' ')"
adb shell appops set "$PKG" SYSTEM_ALERT_WINDOW allow 2>&1 | tee -a "$OUT/timeline.txt"
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS 2>/dev/null || true

note "--- mark the first-run notices as seen, so they cannot cover the screen"
adb shell am force-stop "$PKG" 2>/dev/null || true
cat > "$OUT/aimbuddy_prefs.xml" <<'XML'
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <boolean name="oss_notice_shown" value="true" />
    <boolean name="model_guide_shown" value="true" />
</map>
XML
adb shell "mkdir -p /data/data/$PKG/shared_prefs"
adb push "$OUT/aimbuddy_prefs.xml" "/data/data/$PKG/shared_prefs/aimbuddy_prefs.xml" 2>&1 | tee -a "$OUT/timeline.txt"
UID_APP=$(adb shell stat -c %u "/data/data/$PKG" 2>/dev/null | tr -d '\r')
adb shell "chown $UID_APP:$UID_APP /data/data/$PKG/shared_prefs/aimbuddy_prefs.xml 2>/dev/null; chmod 660 /data/data/$PKG/shared_prefs/aimbuddy_prefs.xml"
cat > "$OUT/settings.cfg" <<'CFG'
confidence=0.25
detectionZoneRadius=540
showCount=1
showSnapLine=1
showLabels=1
showAimPoint=1
showDetectionArea=1
showAimReach=1
showPerformance=1
CFG
adb shell "mkdir -p /data/data/$PKG/files"
adb push "$OUT/settings.cfg" "/data/data/$PKG/files/settings.cfg" 2>&1 | tee -a "$OUT/timeline.txt"
adb shell "chown $UID_APP:$UID_APP /data/data/$PKG/files/settings.cfg 2>/dev/null; chmod 660 /data/data/$PKG/files/settings.cfg"
note "settings.cfg: $(adb shell cat /data/data/$PKG/files/settings.cfg 2>&1 | tr '\n' ' ')"
note "app uid: $UID_APP"
note "prefs: $(adb shell cat /data/data/$PKG/shared_prefs/aimbuddy_prefs.xml 2>&1 | tr '\n' ' ')"

note "--- can anything inject a touch here"
note "su binary: $(adb shell 'which su || ls /system/xbin/su /system/bin/su 2>/dev/null' 2>&1 | tr -d '\r' | tr '\n' ' ')"
note "su id: $(adb shell su -c id 2>&1 | tr -d '\r' | head -1)"

note "--- launch"
note "--- rotation mode: ${ROTATE:-after}"
case "${ROTATE:-after}" in
  before)
    note "landscape before the app is launched"
    adb shell settings put system accelerometer_rotation 0 2>&1 | tee -a "$OUT/timeline.txt"
    adb shell settings put system user_rotation 1 2>&1 | tee -a "$OUT/timeline.txt"
    sleep 4 ;;
  portrait)
    note "portrait, and it stays portrait"
    adb shell settings put system accelerometer_rotation 0 2>&1 | tee -a "$OUT/timeline.txt"
    adb shell settings put system user_rotation 0 2>&1 | tee -a "$OUT/timeline.txt"
    sleep 2 ;;
  shape)
    note "landscape, and a display shape the capture does not share"
    adb shell settings put system accelerometer_rotation 0 2>&1 | tee -a "$OUT/timeline.txt"
    adb shell settings put system user_rotation 1 2>&1 | tee -a "$OUT/timeline.txt"
    adb shell wm size 2400x1080 2>&1 | tee -a "$OUT/timeline.txt"
    sleep 3 ;;
esac
adb shell am start -n "$PKG/com.aimbuddy.MainActivity" 2>&1 | tee -a "$OUT/timeline.txt"
sleep 12
clear_dialogs
shot 01-main; dump 01-main
note "01 texts: $(texts 01-main)"
xy=$(tap "$OUT/01-main.xml" '^الإعدادات$|^Settings$')
if [ -n "${xy:-}" ]; then
  note "tap Settings at $xy"
  adb shell input tap $xy
  sleep 5
  shot 01b-settings
  dump 01b-settings
  note "01b texts: $(texts 01b-settings)"
  note "--- scroll the settings screen, looking for the detection block"
  for i in 1 2 3 4 5; do
    adb shell input swipe 540 1800 540 700 250
    sleep 1
    shot "01c-settings-scroll$i"
    dump "01c-settings-scroll$i"
    note "scroll$i texts: $(texts 01c-settings-scroll$i)"
  done
  adb shell input keyevent 4
  sleep 3
else
  note "no Settings row on the main screen"
fi

note "--- press Start once: with no model the app opens its model screen instead"
xy=$(tap "$OUT/01-main.xml" '^Start$|^ابدأ$|ابدأ التصويب')
if [ -n "${xy:-}" ]; then note "tap Start at $xy"; adb shell input tap $xy; sleep 8; else note "Start not found on the main screen"; fi
clear_dialogs
shot 02-model-screen; dump 02-model-screen
note "02 texts: $(texts 02-model-screen)"

note "--- take a model from the app's own store"
xy=$(tap "$OUT/02-model-screen.xml" '^Get$|^نزّل$')
[ -n "${xy:-}" ] || xy=$(tap "$OUT/02-model-screen.xml" '^Get$|^Download$|^تنزيل$|^نزّل$')
if [ -n "${xy:-}" ]; then note "tap Get at $xy"; adb shell input tap $xy; else note "no Get button on the model screen"; fi
for i in $(seq 1 12); do
  sleep 5
  clear_dialogs
  dump model-$i
  t=$(texts model-$i)
  case "$t" in *"In use"*|*"مثبّت"*|*"قيد الاستخدام"*) note "model ready at poll $i: $(echo "$t" | cut -c1-200)"; break;; esac
  if [ "$i" = 12 ]; then note "model not ready; last texts: $(echo "$t" | cut -c1-300)"; fi
done
shot 03-model-ready; dump 03-model-ready
note "03 texts: $(texts 03-model-ready)"
note "settings.cfg: $(adb shell cat /data/data/$PKG/files/settings.cfg 2>&1 | tr '\n' ' ' | cut -c1-400)"
note "touch access line: $(texts 05-started | grep -o 'Touch access[^"]*' | cut -c1-80)"

note "--- Shizuku: skipped in this run (its Developer options screen swallowed the Start tap in run 52697611804)"

note "--- the accessibility service: the third touch route, needs no root and no Shizuku"
adb shell settings put secure accessibility_enabled 1 2>&1 | tee -a "$OUT/timeline.txt"
adb shell settings put secure enabled_accessibility_services "$PKG/com.aimbuddy.TouchAccessibilityService" 2>&1 | tee -a "$OUT/timeline.txt"
sleep 4
note "accessibility services: $(adb shell settings get secure enabled_accessibility_services 2>&1 | tr -d '\r')"
note "accessibility enabled: $(adb shell settings get secure accessibility_enabled 2>&1 | tr -d '\r')"
note "accessibility bound: $(adb shell dumpsys accessibility 2>/dev/null | grep -iE 'aimbuddy|TouchAccessibility' | head -3 | tr -d '\r' | tr '\n' '|' | cut -c1-300)"

note "--- make sure nothing else is on top: close Shizuku if an older run left it installed"
adb shell am force-stop moe.shizuku.privileged.api 2>/dev/null || true
adb shell am force-stop "$PKG" 2>/dev/null || true
sleep 2
adb shell am start -n "$PKG/com.aimbuddy.MainActivity" >/dev/null 2>&1
sleep 8
clear_dialogs
dump 03b-main; note "03b texts: $(texts 03b-main)"

note "--- back to the main screen, then start the assist"
# The main screen already carries Start once a model is in use, so try Start first and only look for Done when it is
# missing. Never press BACK here: on the main screen that leaves the app and the taps after it land on the launcher.
adb shell am start -n "$PKG/com.aimbuddy.MainActivity" >/dev/null 2>&1
sleep 6
clear_dialogs
dump 04-main; note "04 texts: $(texts 04-main)"
xy=$(tap "$OUT/04-main.xml" '^Start$|^ابدأ$')
if [ -z "${xy:-}" ]; then
  xy=$(tap "$OUT/04-main.xml" '^Done$|^تم$')
  if [ -n "${xy:-}" ]; then
    note "tap Done at $xy"; adb shell input tap $xy; sleep 6; clear_dialogs; dump 04-main
    note "04 texts after Done: $(texts 04-main)"
  else
    note "neither Start nor Done on the main screen"
  fi
fi
xy=$(tap "$OUT/04-main.xml" '^Start$|^ابدأ$')
if [ -n "${xy:-}" ]; then note "tap Start at $xy"; adb shell input tap $xy; else note "Start not found on the main screen"; fi
sleep 12
clear_dialogs
shot 05-started; dump 05-started
note "05 texts: $(texts 05-started)"
adb shell dumpsys activity services "$PKG" > "$OUT/services.txt" 2>&1
note "service: $(grep -i -m3 'ServiceRecord\|Assist' "$OUT/services.txt" | tr -d '\r' | tr '\n' '|' | cut -c1-300)"

note "--- the screen on its side, so a still frame fills it"
if [ "${ROTATE:-after}" != "portrait" ]; then
  adb shell settings put system accelerometer_rotation 0
  adb shell settings put system user_rotation 1
fi
sleep 4
note "size: $(adb shell wm size | tr -d '\r')"

note "--- the still frames, one after another"
TEST_IMG_URL="${TEST_IMG_URL:-https://github.com/alhsryahmd266-jpg/aim-models/releases/download/s-x86_64-test/cod-test-frame.jpg}"
INDEX=0
for URL in $(echo "$TEST_IMG_URL" | tr ',' ' '); do
  INDEX=$((INDEX+1))
  note "frame $INDEX: $URL"
  curl -sSL -o "$OUT/frame$INDEX.jpg" "$URL" && ls -l "$OUT/frame$INDEX.jpg" | tee -a "$OUT/timeline.txt"
  adb push "$OUT/frame$INDEX.jpg" "/sdcard/Pictures/frame$INDEX.jpg" 2>&1 | tee -a "$OUT/timeline.txt"
  adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/Pictures/frame$INDEX.jpg" >/dev/null 2>&1 || true
  adb shell am start -a android.intent.action.VIEW -d "file:///sdcard/Pictures/frame$INDEX.jpg" -t image/jpeg 2>&1 | tee -a "$OUT/timeline.txt"
  sleep 10
  clear_dialogs
  shot 06-frame-$INDEX; dump 06-frame-$INDEX
  note "06.$INDEX texts: $(texts 06-frame-$INDEX)"
  for i in $(seq 1 6); do
    shot 07-frame${INDEX}-burst$i
    sleep 1
  done
done
note "bursts done at $(date -u +%H:%M:%S)"
adb shell dumpsys window windows > "$OUT/windows-overlay.txt" 2>&1
note "overlay windows: $(grep -i "$PKG" "$OUT/windows-overlay.txt" | grep -i 'Window{' | tr -d '\r' | tr '\n' '|' | cut -c1-600)"
adb shell dumpsys activity services "$PKG" > "$OUT/services-after.txt" 2>&1
note "service after: $(grep -i -m3 'ServiceRecord\|Assist' "$OUT/services-after.txt" | tr -d '\r' | tr '\n' '|' | cut -c1-300)"
note "pid: $(adb shell pidof "$PKG" 2>/dev/null | tr -d '\r\n ')"

adb logcat -d > "$OUT/logcat-all.txt" 2>&1
adb logcat -d 2>/dev/null | grep -iE 'FATAL|AndroidRuntime|VerifyError' > "$OUT/fatal.txt" || true
note "fatal lines: $(wc -l < "$OUT/fatal.txt")"
note "app fatal: $(grep -c "$PKG" "$OUT/fatal.txt" 2>/dev/null || echo 0)"
