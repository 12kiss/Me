#!/bin/bash
# La version 1058 s'installe elle-même en 1059, pendant que la personne est ailleurs.
P=com.colombe.colombe
version() { adb shell dumpsys package $P | grep -m1 versionCode | tr -d '\r'; }
adb install -r maj-1058.apk && echo "MAJ avant $(version)"
adb shell dumpsys package $P | grep -i "UPDATE_PACKAGES_WITHOUT" | head -2 | sed 's/^/MAJ /'
adb shell appops set $P REQUEST_INSTALL_PACKAGES allow
adb shell am start -n $P/.MainActivity >/dev/null; sleep 12
adb shell mkdir -p /sdcard/Android/data/$P/files
adb push maj-1059.apk /sdcard/Android/data/$P/files/suite.apk | tail -1
adb shell ls -l /sdcard/Android/data/$P/files | sed 's/^/MAJ fichier /'
adb shell am force-stop $P; adb logcat -c
adb shell am start -n $P/.MainActivity >/dev/null; sleep 12
adb shell cmd jobscheduler run -f $P 7345 2>&1 | sed 's/^/MAJ ouverte (doit être absente) : /'
adb shell input keyevent KEYCODE_HOME; sleep 4
adb shell cmd jobscheduler run -f $P 7345 2>&1 | sed 's/^/MAJ quittée : /'
sleep 25
echo "MAJ après $(version)"
adb shell dumpsys activity activities | grep -m2 -i "ResumedActivity" | sed 's/^/MAJ écran /'
adb logcat -d | grep -E "COLOMBE|MAJ |FATAL|PackageInstaller|INSTALL_FAILED" | grep -v "Instant App" | head -20 | sed 's/^/JOURNAL /'
adb shell am start -n $P/.MainActivity >/dev/null; sleep 10
adb shell pidof $P && echo "MAJ rouverte"
