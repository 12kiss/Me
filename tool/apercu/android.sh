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
