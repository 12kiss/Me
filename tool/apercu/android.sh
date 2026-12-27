#!/bin/bash
# Installe et ouvre la vraie application sur un Android vide.
apk=build/app/outputs/flutter-apk/app-release.apk
adb install -r "$apk" && echo "INSTALLATION OK" || echo "INSTALLATION REFUSEE"
adb logcat -c
adb shell monkey -p com.colombe.colombe -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 45
adb shell pidof com.colombe.colombe && echo "APPLICATION OUVERTE" || echo "APPLICATION FERMEE"
adb logcat -d | grep -E "FATAL|AndroidRuntime|E/flutter|E flutter" | head -60 | sed 's/^/JOURNAL /'
adb exec-out screencap -p > ecran.png
python3 -c "import PIL" 2>/dev/null || pip install -q pillow
python3 - <<'P'
import base64, io, os
from PIL import Image
image = Image.open('ecran.png').convert('RGB'); image.thumbnail((430, 960))
out = io.BytesIO(); image.save(out, 'JPEG', quality=60); data = base64.b64encode(out.getvalue()).decode()
for i in range(0, len(data), 6000): print('IMG android', i // 6000, data[i:i + 6000])
P

# Le répertoire : un contact ajouté, l'accord donné, puis la vraie lecture par COLOMBE.
adb uninstall com.colombe.colombe >/dev/null
adb install -r essai-contacts.apk >/dev/null && echo "ESSAI CONTACTS INSTALLE"
C=content://com.android.contacts
adb shell content insert --uri $C/raw_contacts --bind account_type:n: --bind account_name:n:
id=$(adb shell content query --uri $C/raw_contacts --projection _id | grep -o '_id=[0-9]*' | tail -1 | cut -d= -f2)
adb shell content insert --uri $C/data --bind raw_contact_id:i:$id --bind mimetype:s:vnd.android.cursor.item/name --bind data1:s:Rose
adb shell content insert --uri $C/data --bind raw_contact_id:i:$id --bind mimetype:s:vnd.android.cursor.item/phone_v2 --bind data1:s:0812345678 --bind data2:i:2
adb shell pm revoke com.colombe.colombe android.permission.READ_CONTACTS
adb logcat -c
adb shell monkey -p com.colombe.colombe -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 20
adb shell uiautomator dump /sdcard/vue.xml >/dev/null; adb shell cat /sdcard/vue.xml > vue.xml
python3 - <<'P'
import re, subprocess
text = open('vue.xml', encoding='utf-8', errors='ignore').read()
found = re.search(r'resource-id="[^"]*permission_allow_button"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', text)
print('DEMANDE DE PERMISSION', 'affichee' if found else 'ABSENTE')
if found:
    a, b, c, d = map(int, found.groups())
    subprocess.run(['adb', 'shell', 'input', 'tap', str((a + c) // 2), str((b + d) // 2)])
P
sleep 8
adb logcat -d | grep -E "CONTACTS LUS|FICHIER|FATAL" | head -9 | sed 's/^/JOURNAL /'
adb shell find /sdcard -path '*COLOMBE*' -type f | sed 's/^/TROUVE /'

# Le partage d'écran : l'accord donné, puis une autre application devant.
sleep 6
for essai in 1 2 3; do
  adb shell uiautomator dump /sdcard/vue.xml >/dev/null; adb shell cat /sdcard/vue.xml > vue.xml
  python3 - <<'P'
import re, subprocess
text = open('vue.xml', encoding='utf-8', errors='ignore').read()
print('VUE', re.findall(r'text="([^"]+)"', text)[:12])
found = re.search(r'resource-id="android:id/button1"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', text)
print('DEMANDE ECRAN', 'affichee' if found else 'absente')
if found:
    a, b, c, d = map(int, found.groups())
    subprocess.run(['adb', 'shell', 'input', 'tap', str((a + c) // 2), str((b + d) // 2)])
P
  sleep 3
done
adb shell dumpsys activity services com.colombe.colombe | grep -E "ScreenService|isForeground" | head -4 | sed 's/^/SERVICE /'
adb shell am start -a android.settings.SETTINGS >/dev/null
sleep 25
adb logcat -d | grep -E "ECRAN|FATAL|SecurityException" | head -20 | sed 's/^/JOURNAL /'
