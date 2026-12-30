#!/bin/bash
# Position et empreinte dans l'émulateur.
P=com.colombe.colombe
adb install -r essai.apk
adb emu geo fix 30.2524 1.5593
# Un code d'écran, puis une empreinte enregistrée dans les réglages.
adb shell locksettings set-pin 1111
adb shell am start -a android.settings.FINGERPRINT_ENROLL; sleep 6
toucher() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml | python3 -c "
import re,sys
x=sys.stdin.read()
for w in sys.argv[1:]:
    m=re.search(r'text=\"'+w+r'\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"',x,re.I)
    if m: a=list(map(int,m.groups())); print((a[0]+a[2])//2,(a[1]+a[3])//2); break" "$@" | while read x y; do adb shell input tap $x $y; done; }
adb shell input text 1111; adb shell input keyevent 66; sleep 4
for i in 1 2 3 4 5; do toucher 'More' 'I agree' 'Agree' 'Next' 'Start'; sleep 2; done
for i in $(seq 1 12); do adb emu finger touch 1; sleep 1; adb emu finger remove 1; sleep 1; done
toucher 'Done' 'Next'; sleep 2; adb shell input keyevent 3
adb shell dumpsys fingerprint | head -30 | grep -i "count\|enrol" | sed 's/^/MESURE /'
adb logcat -c
adb shell pm grant $P android.permission.ACCESS_FINE_LOCATION
adb shell am start -n $P/.MainActivity; sleep 8
for i in 1 2 3 4; do adb emu geo fix 30.2524 1.5593; sleep 2; done
adb emu finger touch 1; sleep 1; adb emu finger remove 1; sleep 5
adb emu finger touch 1; sleep 1; adb emu finger remove 1; sleep 3
adb logcat -d | grep -i "ESSAI \|FATAL\|AndroidRuntime" | sed 's/^/MESURE /'
exit 0
