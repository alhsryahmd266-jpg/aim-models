#!/usr/bin/env bash
# Install an AimBuddy APK on the emulator, launch it, screenshot the main screen and the settings/report dialog,
# and keep the logcat. Written for bash: the emulator runner's default shell has no functions.
set -u
OUT=artifacts
mkdir -p "$OUT"
PKG=com.aimbuddy.ar2black31
APK_URL="${APK_URL:?APK_URL is required}"
note() { echo "$1" | tee -a "$OUT/timeline.txt"; }
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml > "$OUT/$1.xml" 2>/dev/null; }
tap() { python3 - "$1" "$2" <<'PY'
import re, sys, xml.etree.ElementTree as ET
path, words = sys.argv[1], sys.argv[2]
try:
    root = ET.parse(path).getroot()
except Exception:
    sys.exit(1)
want = [w for w in words.split('|') if w]
for node in root.iter('node'):
    label = (node.get('text') or '') + ' ' + (node.get('content-desc') or '')
    if any(w in label for w in want):
        b = node.get('bounds') or ''
        m = re.findall(r'\d+', b)
        if len(m) == 4:
            x = (int(m[0]) + int(m[2])) // 2
            y = (int(m[1]) + int(m[3])) // 2
            print(x, y)
            sys.exit(0)
sys.exit(1)
PY
}

adb wait-for-device
for i in $(seq 1 90); do
  b=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
  [ "$b" = "1" ] && break
  sleep 2
done
note "boot_completed=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
# Root is the touch route the app can use without Shizuku, and on this emulator adbd can become root.
adb root 2>&1 | tee -a "$OUT/timeline.txt"
sleep 3
adb wait-for-device
note "adb id: $(adb shell id 2>&1 | tr -d '\r')"
note "su -c id: $(adb shell 'su -c id' 2>&1 | tr -d '\r' | head -2 | tr '\n' '|')"
note "su 0 sh -c id: $(adb shell 'su 0 sh -c id' 2>&1 | tr -d '\r' | head -2 | tr '\n' '|')"
sleep 5
adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
adb logcat -c || true
note "apk=$APK_URL"
curl -sSL -o "$OUT/app.apk" "$APK_URL" || note "download failed"
ls -l "$OUT/app.apk" | tee -a "$OUT/timeline.txt"
sha256sum "$OUT/app.apk" | tee -a "$OUT/timeline.txt"
adb install -r -g "$OUT/app.apk" 2>&1 | tee "$OUT/install.txt"
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || adb shell am start -n "$PKG/.MainActivity" >/dev/null 2>&1
sleep 15
shot 01-main
dump 01-main
note "pid=$(adb shell pidof "$PKG" 2>/dev/null | tr -d '\r\n ')"
note "resumed=$(adb shell dumpsys activity activities 2>/dev/null | grep -m1 -E 'mResumedActivity|topResumedActivity')"
# The app can open straight on the Models screen: look at the Installed tab, which is the list the bundled models
# must appear in without any import.
xy=$(tap "$OUT/01-main.xml" 'Installed|المثبتة|Установленные|已安装')
if [ -n "${xy:-}" ]; then
  note "tap Installed at $xy"; adb shell input tap $xy; sleep 4; shot 01c-installed; dump 01c-installed
  note "installed tab text: $(grep -o 'text=\"[^\"]*\"' "$OUT/01c-installed.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-400)"
fi
# The first-run dialog ("Free and open source") covers the screen: dismiss it before looking for Settings.
xy=$(tap "$OUT/01-main.xml" 'Got it|حسناً|تم|Понятно|知道了|Open GitHub')
if [ -n "${xy:-}" ]; then
  note "dismiss dialog at $xy"; adb shell input tap $xy; sleep 3; shot 01b-after-dialog; dump 01b-after-dialog
fi
# The floating button: start the assist, accept the capture consent, then tap the button and look at what it does.
note "--- panel test"
# The emulator's own launcher can hang (software GPU): dismiss any "isn't responding" dialog before touching the app.
# The launcher ANRs on this emulator (software GPU) and its dialog swallows every tap. Kill the launcher rather than
# tapping Wait: a dead launcher is replaced, a dialog in front of the app is not.
adb shell am force-stop com.google.android.apps.nexuslauncher 2>/dev/null || true
adb shell am force-stop com.android.launcher3 2>/dev/null || true
sleep 2
adb shell am start -n "$PKG/.MainActivity" >/dev/null 2>&1 || true
sleep 8
for attempt in 1 2 3; do
  dump anr-$attempt
  if grep -q "isn't responding" "$OUT/anr-$attempt.xml" 2>/dev/null; then
    xy=$(tap "$OUT/anr-$attempt.xml" 'Wait|انتظار|Подождать|等待')
    [ -n "${xy:-}" ] || xy=$(tap "$OUT/anr-$attempt.xml" 'Close app|إغلاق|Закрыть|关闭')
    if [ -n "${xy:-}" ]; then
      note "dismissed an ANR dialog at $xy (attempt $attempt)"
      adb shell input tap $xy; sleep 4
      adb shell am start -n "$PKG/.MainActivity" >/dev/null 2>&1 || true
      sleep 6
    else
      note "an ANR dialog with no button found (attempt $attempt)"; break
    fi
  else
    note "no ANR dialog (attempt $attempt)"; break
  fi
done
# The floating panel and the boxes are drawn over other apps, which needs this special permission. -g does not grant it.
adb shell appops set com.aimbuddy.ar2black31 SYSTEM_ALERT_WINDOW allow 2>&1 | tee -a "$OUT/timeline.txt"
# Shizuku is the touch route the app is built around, and adb can start it: it is the only way the assist runs here.
note "--- shizuku"
SZ_URL=$(curl -s https://api.github.com/repos/RikkaApps/Shizuku/releases/latest | python3 -c "import json,sys;d=json.load(sys.stdin);print([a['browser_download_url'] for a in d.get('assets',[]) if a['name'].endswith('.apk')][0])" 2>/dev/null)
note "shizuku url: $SZ_URL"
if [ -n "${SZ_URL:-}" ]; then
  curl -sSL -o "$OUT/shizuku.apk" "$SZ_URL" && ls -l "$OUT/shizuku.apk" | tee -a "$OUT/timeline.txt"
  adb install -r "$OUT/shizuku.apk" 2>&1 | tee -a "$OUT/shizuku-install.txt"
  adb shell am start -n moe.shizuku.privileged.api/.MainActivity >/dev/null 2>&1 || true
  sleep 15
  shot 03-shizuku; dump 03-shizuku
  note "shizuku screen: $(grep -o 'text=\"[^\"]*\"' "$OUT/03-shizuku.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-300)"
  # The app writes start.sh next to its own files on first launch; without it there is nothing to run.
  adb shell ls -l /sdcard/Android/data/moe.shizuku.privileged.api/ 2>&1 | tee -a "$OUT/timeline.txt"
  for START in /sdcard/Android/data/moe.shizuku.privileged.api/start.sh /storage/emulated/0/Android/data/moe.shizuku.privileged.api/start.sh; do
    if adb shell test -f "$START" 2>/dev/null; then
      note "starting shizuku from $START"
      adb shell sh "$START" 2>&1 | tee -a "$OUT/timeline.txt"
      break
    fi
  done
  sleep 8
  note "shizuku process: $(adb shell "ps -A | grep -i shizuku" 2>/dev/null | tr -d '\r' | tr '\n' '|' | cut -c1-200)"
  shot 03b-shizuku-started; dump 03b-shizuku-started
  note "shizuku screen: $(grep -o 'text=\"[^\"]*\"' "$OUT/03b-shizuku-started.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-300)"
fi
note "overlay permission: $(adb shell appops get com.aimbuddy.ar2black31 SYSTEM_ALERT_WINDOW 2>&1 | tr -d '\r')"
adb shell am start -n com.aimbuddy.ar2black31/com.aimbuddy.MainActivity >/dev/null 2>&1 || true
sleep 8
shot 01d-home; dump 01d-home
note "home nodes: $(grep -o 'text=\"[^\"]*\"' "$OUT/01d-home.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-300)"
note "home descs: $(grep -o 'content-desc=\"[^\"]*\"' "$OUT/01d-home.xml" 2>/dev/null | sed 's/content-desc=//' | tr '\n' ' ' | cut -c1-300)"
# The app opens on the Models screen; the Start button is on the screen behind it, so go back first.
adb shell input keyevent KEYCODE_BACK; sleep 4
shot 01e-app-home; dump 01e-app-home
note "app home nodes: $(grep -o 'text=\"[^\"]*\"' "$OUT/01e-app-home.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-400)"
adb shell am start -n "$PKG/.MainActivity" >/dev/null 2>&1 || true
sleep 6
dump 01f-app-front
note "app front: $(grep -o 'content-desc=\"[^\"]*\"' "$OUT/01f-app-front.xml" 2>/dev/null | sed 's/content-desc=//' | tr '\n' ' ' | cut -c1-200)"
xy=$(tap "$OUT/01f-app-front.xml" 'Start|ابدأ|ابدأ التصويب|Начать|开始')
[ -n "${xy:-}" ] || xy=$(tap "$OUT/01e-app-home.xml" 'Start|ابدأ|ابدأ التصويب|Начать|开始')
[ -n "${xy:-}" ] || xy=$(tap "$OUT/01-main.xml" 'Start|ابدأ|ابدأ التصويب|Начать|开始')
if [ -n "${xy:-}" ]; then note "tap start at $xy"; adb shell input tap $xy; else note "start not found"; fi
sleep 8
shot 05-consent; dump 05-consent
xy=$(tap "$OUT/05-consent.xml" 'Start now|بدء الآن|السماح|Allow|Начать сейчас|立即开始|While using|أثناء الاستخدام|OK|موافق|Continue|متابعة|Agree|أوافق')
if [ -n "${xy:-}" ]; then note "tap consent at $xy"; adb shell input tap $xy; else note "consent text not found"; fi
sleep 8
shot 05b-consent2; dump 05b-consent2
# Touch access is what the assist starts through. Without it Start does nothing and no overlay is ever created,
# which is exactly what the previous run showed. Open the row and try the root route.
if grep -q 'Not set up' "$OUT/05b-consent2.xml" 2>/dev/null; then
  note "touch access not set up: opening it"
  xy=$(tap "$OUT/05b-consent2.xml" 'Touch access|الوصول إلى اللمس|Доступ к касаниям|触控方式')
  if [ -n "${xy:-}" ]; then
    adb shell input tap $xy; sleep 5; shot 05c-touch; dump 05c-touch
    note "touch screen: $(grep -o 'text=\"[^\"]*\"' "$OUT/05c-touch.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-400)"
    xy=$(tap "$OUT/05c-touch.xml" 'Shizuku|شيزوكو')
    [ -n "${xy:-}" ] || xy=$(tap "$OUT/05c-touch.xml" 'Root|روت|Суперпользователь|超级用户|Grant|السماح|Allow|Try|جرّب')
    if [ -n "${xy:-}" ]; then
      note "tap root route at $xy"; adb shell input tap $xy; sleep 6; shot 05d-touch2; dump 05d-touch2
      note "after root: $(grep -o 'text=\"[^\"]*\"' "$OUT/05d-touch2.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-400)"
    else
      note "no root route on the touch screen"
    fi
    adb shell input keyevent KEYCODE_BACK; sleep 3
  else
    note "touch access row not tappable"
  fi
  shot 05e-after-touch; dump 05e-after-touch
  xy=$(tap "$OUT/05e-after-touch.xml" 'Start|ابدأ|ابدأ التصويب|Начать|开始')
  if [ -n "${xy:-}" ]; then note "tap start again at $xy"; adb shell input tap $xy; sleep 10; else note "start not found after touch setup"; fi
  shot 05f-started; dump 05f-started
  note "after start: $(grep -o 'text=\"[^\"]*\"' "$OUT/05f-started.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-400)"
  # The capture consent shows up here, in the dump taken right after Start, not in 05-consent.
  xy=$(tap "$OUT/05f-started.xml" 'Start now|بدء الآن|Начать сейчас|立即开始')
  if [ -n "${xy:-}" ]; then
    note "tap capture consent at $xy"; adb shell input tap $xy; sleep 10
    shot 05g-consented; dump 05g-consented
    note "after consent2: $(grep -o 'text=\"[^\"]*\"' "$OUT/05g-consented.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-400)"
    note "assist service 2: $(adb shell dumpsys activity services com.aimbuddy.ar2black31 2>/dev/null | grep -m3 -i 'ServiceRecord\|Assist' | tr -d '\r' | tr '\n' '|' | cut -c1-300)"
    adb shell dumpsys window windows > "$OUT/windows-started.txt" 2>&1
    note "aimbuddy windows started: $(grep -i 'aimbuddy' "$OUT/windows-started.txt" | grep -i 'Window{' | tr -d '\r' | tr '\n' '|' | cut -c1-800)"
    adb shell ls -l /sdcard/Android/data/com.aimbuddy.ar2black31/files/ 2>&1 | tee -a "$OUT/timeline.txt"
    adb shell ls -l /sdcard/Android/data/com.aimbuddy.ar2black31/files/reports/ 2>&1 | tee -a "$OUT/timeline.txt"
  else
    note "no capture consent after start"
  fi
fi
note "after consent: $(grep -o 'text=\"[^\"]*\"' "$OUT/05b-consent2.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-300)"
# The assist service and its overlay windows: the one record that says whether a floating button exists, whatever
# the screenshot shows.
adb shell dumpsys activity services com.aimbuddy.ar2black31 > "$OUT/services.txt" 2>&1
note "assist service: $(grep -i -m3 'ServiceRecord\|isForeground\|Assist' "$OUT/services.txt" | tr -d '\r' | tr '\n' '|' | cut -c1-300)"
adb shell dumpsys window windows > "$OUT/windows.txt" 2>&1
note "aimbuddy windows: $(grep -i 'aimbuddy' "$OUT/windows.txt" | grep -i 'Window{' | tr -d '\r' | tr '\n' '|' | cut -c1-600)"

# The run must survive the app being closed. Removing the task is what a player does with the swipe, and the service is
# meant to keep the assist, the overlay and the touch helper alive after it. Then a plain system kill of the process
# shows whether a sticky service comes back on its own.
adb shell input keyevent KEYCODE_APP_SWITCH > /dev/null 2>&1
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1
sleep 3
adb shell dumpsys activity services com.aimbuddy.ar2black31 > "$OUT/services-after-recents.txt" 2>&1
note "assist service after recents: $(grep -i -m3 'ServiceRecord\|Assist' "$OUT/services-after-recents.txt" | tr -d '\r' | tr '\n' | tr '|' | cut -c1-300)"
adb shell am kill com.aimbuddy.ar2black31 > /dev/null 2>&1
sleep 6
adb shell dumpsys activity services com.aimbuddy.ar2black31 > "$OUT/services-after-kill.txt" 2>&1
note "assist service after kill: $(grep -i -m3 'ServiceRecord\|Assist' "$OUT/services-after-kill.txt" | tr -d '\r' | tr '\n' | tr '|' | cut -c1-300)"
sleep 4
shot 06-panel; dump 06-panel
# The panel sits over whatever is on screen, so with AimBuddy in front it may be hidden on purpose: go to the home
# screen and look again, which is the state a player is in when the game is open.
adb shell input keyevent KEYCODE_HOME; sleep 6
shot 09-home-with-panel; dump 09-home-with-panel
note "panel over home: $(grep -o 'text=\"[^\"]*\"' "$OUT/09-home-with-panel.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-200)"
note "panel nodes: $(grep -o 'text=\"[^\"]*\"' "$OUT/06-panel.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-300)"
adb shell dumpsys window windows > "$OUT/windows-home.txt" 2>&1
note "aimbuddy windows on home: $(grep -i 'aimbuddy' "$OUT/windows-home.txt" | grep -i 'Window{' | tr -d '\r' | tr '\n' '|' | cut -c1-600)"
xy=$(tap "$OUT/06-panel.xml" 'AimBuddy|الهدف|هدف')
if [ -n "${xy:-}" ]; then note "tap panel at $xy"; else note "panel text not found, tapping the right edge"; xy="1010 1170"; fi
adb shell input tap $xy
sleep 4
shot 07-after-panel-tap; dump 07-after-panel-tap
adb shell input tap $xy
sleep 4
shot 08-after-second-tap; dump 08-after-second-tap
note "after taps: $(grep -o 'text=\"[^\"]*\"' "$OUT/08-after-second-tap.xml" 2>/dev/null | sed 's/text=//' | tr '\n' ' ' | cut -c1-300)"

# Settings, then the report, then save it, if the labels can be found.
xy=$(tap "$OUT/01b-after-dialog.xml" 'الإعدادات|Settings|Настройки|设置')
[ -n "${xy:-}" ] || xy=$(tap "$OUT/01-main.xml" 'الإعدادات|Settings|Настройки|设置')
if [ -n "${xy:-}" ]; then
  note "tap settings at $xy"; adb shell input tap $xy; sleep 5; shot 02-settings; dump 02-settings
  for i in 1 2 3; do adb shell input swipe 540 1900 540 900 300; sleep 1; done
sleep 2; dump 02b-settings-scrolled; shot 02b-settings-scrolled
xy=$(tap "$OUT/02b-settings-scrolled.xml" 'التقرير|Report|Отчёт|报告')
[ -n "${xy:-}" ] || xy=$(tap "$OUT/02-settings.xml" 'التقرير|Report|Отчёт|报告')
  if [ -n "${xy:-}" ]; then
    note "tap report at $xy"; adb shell input tap $xy; sleep 5; shot 03-report; dump 03-report
    xy=$(tap "$OUT/03-report.xml" 'حفظ التقرير|Save report|Сохранить отчёт|保存报告')
    if [ -n "${xy:-}" ]; then
      note "tap save at $xy"; adb shell input tap $xy; sleep 6; shot 04-after-save; dump 04-after-save
    else
      note "save button not found in the dump"
    fi
  else
    note "report entry not found in the dump"
  fi
else
  note "settings entry not found in the dump"
fi
note "reports dir: $(adb shell ls /sdcard/Android/data/$PKG/files/reports 2>&1 | tr '\n' ' ')"
adb logcat -d > "$OUT/logcat-all.txt" 2>&1
adb logcat -d 2>/dev/null | grep -iE 'FATAL|AndroidRuntime|VerifyError|am_crash' > "$OUT/fatal.txt" || true
note "fatal=$(wc -l < "$OUT/fatal.txt")"
note "still=$(adb shell pidof "$PKG" 2>/dev/null | tr -d '\r\n ')"
