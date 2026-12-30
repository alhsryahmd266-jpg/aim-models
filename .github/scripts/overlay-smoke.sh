#!/usr/bin/env bash
# Drives the emulator end to end: install the app, install a model from the app's own store,
# bring Shizuku up over adb, start the assist, and screenshot the overlay and its menu.
set -u
OUT=artifacts
mkdir -p "$OUT"
PKG="${PKG:-com.aimbuddy.s2}"
APK_URL="${APK_URL:?APK_URL is required}"
note() { echo "$1" | tee -a "$OUT/timeline.txt"; }
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml > "$OUT/$1.xml" 2>/dev/null; }
texts() { grep -o 'text="[^"]*"' "$OUT/$1.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-500; }
clear_anr() { python3 - "$1" <<'K2WP'
import re, sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    sys.exit(1)
for n in root.iter('node'):
    label = ((n.get('text') or '') + ' ' + (n.get('content-desc') or '')).strip()
    if "isn't responding" in label or 'responding' in label:
        print('yes')
        sys.exit(0)
sys.exit(1)
K2WP
}
command_from_dump() { python3 - "$1" <<'C4KV'
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    sys.exit(1)
for n in root.iter('node'):
    t = (n.get('text') or '') + (n.get('content-desc') or '')
    if 'start.sh' in t or 'app_process' in t:
        print(t.strip())
        break
C4KV
}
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

adb wait-for-device
for i in $(seq 1 90); do
  [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
  sleep 2
done
note "boot_completed=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
adb root 2>&1 | tee -a "$OUT/timeline.txt"
sleep 3; adb wait-for-device
note "adb id: $(adb shell id 2>&1 | tr -d '\r' | cut -c1-60)"
adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
adb logcat -c || true

note "--- install app"
note "apk=$APK_URL"
curl -sSL -o "$OUT/app.apk" "$APK_URL" || note "download failed"
ls -l "$OUT/app.apk" | tee -a "$OUT/timeline.txt"
adb install -r -g "$OUT/app.apk" 2>&1 | tee "$OUT/install.txt"
note "pm path: $(adb shell pm path "$PKG" 2>&1 | tr -d '\r' | tr '\n' ' ')"
adb shell appops set "$PKG" SYSTEM_ALERT_WINDOW allow 2>&1 | tee -a "$OUT/timeline.txt"

note "--- mark the first-run notice as seen, so it cannot cover the screen"
adb shell am force-stop "$PKG" 2>/dev/null || true
UID_APP=$(adb shell stat -c %u "/data/data/$PKG" 2>/dev/null | tr -d '\r')
note "app uid: $UID_APP"
adb shell "mkdir -p /data/data/$PKG/shared_prefs"
adb shell "printf '%s' '<?xml version=\'1.0\' encoding=\'utf-8\' standalone=\'yes\' ?>\n<map>\n    <boolean name=\"oss_notice_shown\" value=\"true\" />\n</map>\n' > /data/data/$PKG/shared_prefs/aimbuddy_prefs.xml"
adb shell "chown $UID_APP:$UID_APP /data/data/$PKG/shared_prefs/aimbuddy_prefs.xml 2>/dev/null; chmod 660 /data/data/$PKG/shared_prefs/aimbuddy_prefs.xml"
note "prefs: $(adb shell cat /data/data/$PKG/shared_prefs/aimbuddy_prefs.xml 2>&1 | tr '\n' ' ')"

note "--- launch and clear the first-run dialog"
adb shell am start -n "$PKG/com.aimbuddy.MainActivity" 2>&1 | tee -a "$OUT/timeline.txt"
sleep 15
shot 01-launch; dump 01-launch
note "01 texts: $(texts 01-launch)"
# The dialog appears a moment after the first frame, so it is looked for over several dumps rather than once.
for i in 1 2 3 4 5 6; do
  xy=$(tap "$OUT/01-launch.xml" 'Got it')
  [ -n "${xy:-}" ] || { sleep 4; dump 01-launch; xy=$(tap "$OUT/01-launch.xml" 'Got it'); }
  if [ -n "${xy:-}" ]; then
    note "tap Got it at $xy (attempt $i)"
    adb shell input tap $xy; sleep 3
    dump 01-launch
    if ! grep -q 'Got it' "$OUT/01-launch.xml" 2>/dev/null; then note "dialog cleared"; break; fi
  else
    note "no dialog (attempt $i)"; break
  fi
done
shot 02-after-dialog; dump 02-after-dialog
note "02 texts: $(texts 02-after-dialog)"

note "--- install a model from the app's own store"
xy=$(tap "$OUT/02-after-dialog.xml" '^Get$' 'AimBuddy General')
[ -n "${xy:-}" ] || xy=$(tap "$OUT/02-after-dialog.xml" '^Get$')
if [ -n "${xy:-}" ]; then note "tap Get at $xy"; adb shell input tap $xy; sleep 5; else note "no Get button found"; fi
shot 04-models; dump 04-models
note "04 texts: $(texts 04-models)"
for i in $(seq 1 24); do
  sleep 5
  dump 05-model-$i
  t=$(texts 05-model-$i)
  case "$t" in *"In use"*|*"Installed"*|*"مثبّت"*|*"قيد الاستخدام"*) note "model installed at poll $i: $(echo "$t" | cut -c1-200)"; break;; esac
  if [ "$i" = 24 ]; then note "model did not install; last texts: $(echo "$t" | cut -c1-300)"; fi
done
shot 05-model; dump 05-model
note "05 texts: $(texts 05-model)"

note "--- shizuku"
SZ_URL=$(curl -s https://api.github.com/repos/RikkaApps/Shizuku/releases/latest | python3 -c "import json,sys;d=json.load(sys.stdin);print([a['browser_download_url'] for a in d.get('assets',[]) if a['name'].endswith('.apk')][0])" 2>/dev/null)
note "shizuku url: $SZ_URL"
if [ -n "${SZ_URL:-}" ]; then
  curl -sSL -o "$OUT/shizuku.apk" "$SZ_URL"
  adb install -r "$OUT/shizuku.apk" 2>&1 | tee "$OUT/shizuku-install.txt"
  adb shell am start -n moe.shizuku.privileged.api/moe.shizuku.manager.MainActivity 2>&1 | tee -a "$OUT/timeline.txt"
  sleep 15
  shot 06-shizuku; dump 06-shizuku
  note "06 texts: $(texts 06-shizuku)"
  note "shizuku dir: $(adb shell ls -l /sdcard/Android/data/moe.shizuku.privileged.api/ 2>&1 | tr '\n' '|' | cut -c1-400)"
  for START in /sdcard/Android/data/moe.shizuku.privileged.api/start.sh /storage/emulated/0/Android/data/moe.shizuku.privileged.api/start.sh; do
    if adb shell test -f "$START" 2>/dev/null; then
      note "running $START"
      adb shell sh "$START" 2>&1 | tee -a "$OUT/timeline.txt"
      break
    fi
  done
  sleep 10
  note "shizuku process: $(adb shell 'ps -A | grep -i shizuku' 2>/dev/null | tr -d '\r' | tr '\n' '|' | cut -c1-300)"
  note "shizuku server running: $(adb shell 'ps -A | grep -i shizuku_server' 2>/dev/null | tr -d '\r' | tr '\n' '|' | cut -c1-200)"
  # The app itself knows the command that starts its server: its own screen shows it behind "View command".
  xy=$(tap "$OUT/06-shizuku.xml" 'View command')
  if [ -z "${xy:-}" ]; then xy=$(tap "$OUT/07-shizuku-after.xml" 'View command'); fi
  if [ -n "${xy:-}" ]; then
    note "tap View command at $xy"
    adb shell input tap $xy; sleep 4
    shot 06b-command; dump 06b-command
    note "06b texts: $(texts 06b-command)"
    CMD=$(command_from_dump "$OUT/06b-command.xml")
    note "command from the screen: $CMD"
    if [ -n "${CMD:-}" ]; then
      RUN="${CMD#adb shell }"
      note "running: $RUN"
      adb shell "$RUN" 2>&1 | tee -a "$OUT/timeline.txt"
      sleep 8
      note "shizuku after command: $(adb shell 'ps -A | grep -i shizuku' 2>/dev/null | tr -d '\r' | tr '\n' '|' | cut -c1-300)"
      shot 06c-shizuku-started; dump 06c-shizuku-started
      note "06c texts: $(texts 06c-shizuku-started)"
    fi
  else
    note "no View command button on the Shizuku screen"
  fi
  shot 07-shizuku-after; dump 07-shizuku-after
  note "07 texts: $(texts 07-shizuku-after)"
fi

note "--- the app's own settings file"
note "settings.cfg: $(adb shell cat /data/data/$PKG/files/settings.cfg 2>&1 | tr '\n' ' ' | cut -c1-600)"

note "--- put a test frame on the screen (a still from the game, not a live game)"
TEST_IMG_URL="${TEST_IMG_URL:-https://github.com/alhsryahmd266-jpg/aim-models/releases/download/s-x86_64-test/cod-test-frame.jpg}"
curl -sSL -o "$OUT/frame.jpg" "$TEST_IMG_URL" && ls -l "$OUT/frame.jpg" | tee -a "$OUT/timeline.txt"
adb push "$OUT/frame.jpg" /sdcard/Pictures/frame.jpg 2>&1 | tee -a "$OUT/timeline.txt"
adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Pictures/frame.jpg >/dev/null 2>&1 || true
adb shell am start -a android.intent.action.VIEW -d file:///sdcard/Pictures/frame.jpg -t image/jpeg 2>&1 | tee -a "$OUT/timeline.txt"
sleep 6
shot 07b-frame; dump 07b-frame
note "07b texts: $(texts 07b-frame)"
# Photos and the gallery both open it zoomed to fit; a small pinch out fills the screen with the picture.
adb shell input keyevent KEYCODE_BACK >/dev/null 2>&1 || true

note "--- start the assist"
adb shell am start -n "$PKG/com.aimbuddy.MainActivity" 2>&1 | tee -a "$OUT/timeline.txt"
sleep 10
for i in 1 2 3 4; do
  dump 08-pre
  xy=$(tap "$OUT/08-pre.xml" 'Got it')
  if [ -n "${xy:-}" ]; then note "dismissed the notice at $xy (attempt $i)"; adb shell input tap $xy; sleep 3; else break; fi
done
# The launcher ANRs on this emulator with software rendering, and its dialog swallows every tap.
adb shell am force-stop com.google.android.apps.nexuslauncher 2>/dev/null || true
adb shell am force-stop com.android.launcher3 2>/dev/null || true
adb shell input keyevent KEYCODE_BACK; sleep 5
dump 08a-home; note "08a texts: $(texts 08a-home)"
if clear_anr "$OUT/08a-home.xml" >/dev/null; then
  xy=$(tap "$OUT/08a-home.xml" 'Wait|انتظار|Подождать')
  if [ -n "${xy:-}" ]; then note "dismissed an ANR dialog at $xy"; adb shell input tap $xy; sleep 4; fi
  adb shell am force-stop com.google.android.apps.nexuslauncher 2>/dev/null || true
  adb shell input keyevent KEYCODE_BACK; sleep 4
  dump 08a-home; note "08a after ANR: $(texts 08a-home)"
fi
shot 08-app-front; dump 08-app-front
note "08 texts: $(texts 08-app-front)"
xy=$(tap "$OUT/08-app-front.xml" '^Start$|^ابدأ$|ابدأ التصويب')
if [ -n "${xy:-}" ]; then note "tap Start at $xy"; adb shell input tap $xy; else note "Start not found"; fi
sleep 10
shot 09-consent; dump 09-consent
note "09 texts: $(texts 09-consent)"
xy=$(tap "$OUT/09-consent.xml" 'Start now|بدء الآن|While using|أثناء الاستخدام|Allow|السماح')
if [ -n "${xy:-}" ]; then note "tap consent at $xy"; adb shell input tap $xy; sleep 12; else note "consent not found"; fi
shot 10-running; dump 10-running
note "10 texts: $(texts 10-running)"
adb shell dumpsys activity services "$PKG" > "$OUT/services.txt" 2>&1
note "service: $(grep -i -m3 'ServiceRecord\|Assist' "$OUT/services.txt" | tr -d '\r' | tr '\n' '|' | cut -c1-300)"
adb shell dumpsys window windows > "$OUT/windows.txt" 2>&1
note "windows: $(grep -i "$PKG" "$OUT/windows.txt" | grep -i 'Window{' | tr -d '\r' | tr '\n' '|' | cut -c1-600)"

note "--- overlay on the home screen"
adb shell input keyevent KEYCODE_HOME; sleep 8
shot 11-home-overlay; dump 11-home-overlay
note "11 texts: $(texts 11-home-overlay)"
note "11 descs: $(grep -o 'content-desc="[^"]*"' "$OUT/11-home-overlay.xml" | sed 's/content-desc=//' | tr '\n' ' ' | cut -c1-300)"
adb shell dumpsys window windows > "$OUT/windows-home.txt" 2>&1
note "windows home: $(grep -i "$PKG" "$OUT/windows-home.txt" | grep -i 'Window{' | tr -d '\r' | tr '\n' '|' | cut -c1-600)"

note "--- open the overlay menu"
xy=$(tap "$OUT/11-home-overlay.xml" 'S v|AimBuddy|الهدف')
if [ -n "${xy:-}" ]; then note "tap panel at $xy"; else note "panel text not found; tapping the right edge"; xy="1010 1170"; fi
adb shell input tap $xy; sleep 6
shot 12-menu; dump 12-menu
note "12 texts: $(texts 12-menu)"
adb shell input tap $xy; sleep 6
shot 13-menu2; dump 13-menu2
note "13 texts: $(texts 13-menu2)"

note "--- settings"
adb shell am start -n "$PKG/com.aimbuddy.MainActivity" >/dev/null 2>&1
sleep 8
shot 14-app; dump 14-app
xy=$(tap "$OUT/14-app.xml" 'الإعدادات|Settings|Настройки|设置')
if [ -n "${xy:-}" ]; then
  note "tap settings at $xy"; adb shell input tap $xy; sleep 6; shot 15-settings; dump 15-settings
  note "15 texts: $(texts 15-settings)"
  for i in 1 2 3; do adb shell input swipe 540 1900 540 900 300; sleep 1; done
  sleep 2; shot 16-settings-scrolled; dump 16-settings-scrolled
  note "16 texts: $(texts 16-settings-scrolled)"
else
  note "settings entry not found"
fi

adb logcat -d > "$OUT/logcat-all.txt" 2>&1
adb logcat -d 2>/dev/null | grep -iE 'FATAL|AndroidRuntime|VerifyError' > "$OUT/fatal.txt" || true
note "fatal lines: $(wc -l < "$OUT/fatal.txt")"
note "app fatal: $(grep -c "$PKG" "$OUT/fatal.txt" 2>/dev/null || echo 0)"
note "pid: $(adb shell pidof "$PKG" 2>/dev/null | tr -d '\r\n ')"
