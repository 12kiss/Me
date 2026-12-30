#!/bin/bash
# L'écran d'appel dans l'émulateur : verrouillé, refus, réponse, raccroché.
P=com.colombe.colombe
adb shell locksettings set-disabled false; adb shell locksettings set-pin 1111
adb install -r essai.apk
adb shell pm grant $P android.permission.POST_NOTIFICATIONS 2>/dev/null
adb shell dumpsys package $P | grep -i "FULL_SCREEN" | head -2 | sed 's/^/MESURE /'
photo() { adb exec-out screencap -p > /tmp/$1.png; python3 - "$1" <<'FIN'
import base64, io, sys
from PIL import Image
i = Image.open(f'/tmp/{sys.argv[1]}.png').convert('RGB'); i.thumbnail((420, 900)); b = io.BytesIO(); i.save(b, 'JPEG', quality=70); t = base64.b64encode(b.getvalue()).decode()
for k in range(0, len(t), 6000): print('IMG', sys.argv[1], k // 6000, t[k:k + 6000])
FIN
}
haut() { adb shell dumpsys activity activities | grep -m1 -i "topResumedActivity\|mResumedActivity\|ResumedActivity" | sed "s/^/MESURE [$1] /"; adb shell dumpsys window | grep -i -m2 "mDreamingLockscreen\|isKeyguardShowing\|mKeyguardShowing\|showing=\|mShowingLockscreen\|keyguardShowing" | sed "s/^/MESURE [$1] /"; adb shell dumpsys power | grep -m1 "mWakefulness=" | sed "s/^/MESURE [$1] /"; }
toucher() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml | python3 -c "
import re,sys
x=sys.stdin.read(); w=sys.argv[1]
m=re.search(r'content-desc=\"'+w+r'\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"',x) or re.search(r'text=\"'+w+r'\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"',x)
if m: a=list(map(int,m.groups())); print((a[0]+a[2])//2,(a[1]+a[3])//2)" "$1" | while read x y; do echo "MESURE touche $1 $x $y"; adb shell input tap $x $y; done; }
attendre() { for i in $(seq 1 90); do adb logcat -d | grep -q "ESSAI $1" && return; sleep 0.5; done; echo "MESURE jamais vu $1"; }
adb logcat -c
adb shell am start -n $P/.MainActivity; sleep 5
adb shell input keyevent 223; sleep 2; haut avant
attendre 'sonne un'; sleep 3; haut un; photo verrou; toucher Refuser; sleep 2; haut refuse
adb shell input keyevent 223
attendre 'sonne deux'; sleep 3; haut deux; photo video; toucher Répondre; sleep 3; photo code; haut code; adb shell input text 1111; adb shell input keyevent 66; sleep 4; haut repond; photo repondu
adb shell input keyevent 3
attendre 'sonne trois'; sleep 3; haut trois; photo allume; attendre raccroche; sleep 2; photo raccroche
adb logcat -d | grep -i "ESSAI \|FATAL\|AndroidRuntime\|COLOMBE " | tail -40 | sed 's/^/MESURE /'
exit 0
