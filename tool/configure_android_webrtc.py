from pathlib import Path
import re


manifest = Path("android/app/src/main/AndroidManifest.xml")
if not manifest.exists():
    raise SystemExit("Android manifest not found; run flutter create first.")

text = manifest.read_text(encoding="utf-8")
permissions = [
    '<uses-permission android:name="android.permission.INTERNET" />',
    '<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />',
    # Android 12 et plus : COLOMBE se met à jour elle-même, sans redemander.
    '<uses-permission android:name="android.permission.UPDATE_PACKAGES_WITHOUT_USER_ACTION" />',
    '<uses-feature android:name="android.hardware.camera" android:required="false" />',
    '<uses-feature android:name="android.hardware.camera.autofocus" android:required="false" />',
    '<uses-permission android:name="android.permission.CAMERA" />',
    '<uses-permission android:name="android.permission.RECORD_AUDIO" />',
    '<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />',
    '<uses-permission android:name="android.permission.CHANGE_NETWORK_STATE" />',
    '<uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />',
    # Lire le répertoire, seulement si la personne accepte.
    '<uses-permission android:name="android.permission.READ_CONTACTS" />',
    # Ouvrir le verrou avec l'empreinte.
    '<uses-permission android:name="android.permission.USE_BIOMETRIC" />',
    # Envoyer sa position une fois, seulement quand la personne le demande.
    '<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />',
    '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />',
    '<uses-feature android:name="android.hardware.location.gps" android:required="false" />',
    # Enregistrer une photo dans la galerie, seulement avant Android 10.
    '<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28" />',
    # Garder le partage d'écran et la voix quand on ouvre une autre application.
    '<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />',
    '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION" />',
    '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE" />',
]
for entry in permissions:
    permission_name = re.search(r'android:name="([^"]+)"', entry).group(1)
    if f'android:name="{permission_name}"' not in text:
        match = re.search(r'<application\b', text)
        if match is None:
            raise SystemExit("Android manifest has no application element.")
        text = text[: match.start()] + f"    {entry}\n" + text[match.start() :]
# Retour dans l'application après la connexion Google.
if "com.colombe.colombe" not in text or 'android:host="connexion"' not in text:
    activity = re.search(r'<activity\b[^>]*android:name="\.MainActivity".*?</activity>', text, re.S)
    if activity is None:
        raise SystemExit("Android manifest has no MainActivity.")
    login = """    <meta-data android:name="flutter_deeplinking_enabled" android:value="false" />
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="com.colombe.colombe" android:host="connexion" />
            </intent-filter>
        </activity>"""
    end = activity.end()
    text = text[: end - len("</activity>")] + login + text[end:]
# La petite fenêtre vidéo quand on sort de l'application pendant un appel.
if "supportsPictureInPicture" not in text:
    text, added = re.subn(r'(android:name="\.MainActivity")', r'\1\n            android:supportsPictureInPicture="true"', text, count=1)
    if added == 0:
        raise SystemExit("MainActivity not found in the manifest.")
# Android 11 et plus : sans cette ligne, la reconnaissance vocale reste invisible.
if "android.speech.RecognitionService" not in text:
    entry = '<intent><action android:name="android.speech.RecognitionService" /></intent>'
    if "</queries>" in text:
        text = text.replace("</queries>", f"    {entry}\n    </queries>", 1)
    else:
        text = text.replace("</manifest>", f"    <queries>{entry}</queries>\n</manifest>", 1)
if ".ScreenService" not in text:
    service = '<service android:name=".ScreenService" android:exported="false" android:foregroundServiceType="mediaProjection|microphone" />'
    text = text.replace("</application>", f"    {service}\n    </application>", 1)
if ".UpdateJob" not in text:
    parts = """    <service android:name=".UpdateJob" android:exported="false" android:permission="android.permission.BIND_JOB_SERVICE" />
        <receiver android:name=".UpdateReceiver" android:exported="false" />
    </application>"""
    text = text.replace("</application>", parts, 1)
# Le nom sous l'icône.
text = text.replace('android:label="colombe"', 'android:label="COLOMBE"')
manifest.write_text(text, encoding="utf-8")

activity_file = next(Path("android/app/src/main").rglob("MainActivity.kt"), None)
if activity_file is None:
    raise SystemExit("MainActivity.kt not found.")
package = re.search(r"(?m)^package\s+\S+", activity_file.read_text(encoding="utf-8"))
if package is None:
    raise SystemExit("MainActivity.kt has no package.")
activity_file.write_text(
    package.group(0) + "\n\n" + Path("tool/android/MainActivity.kt").read_text(encoding="utf-8"),
    encoding="utf-8",
)

build_files = [Path("android/app/build.gradle"), Path("android/app/build.gradle.kts")]
build_file = next((path for path in build_files if path.exists()), None)
if build_file is None:
    raise SystemExit("Android app Gradle file not found.")
gradle = build_file.read_text(encoding="utf-8")
gradle, replacements = re.subn(
    r"(minSdk\s*=\s*)flutter\.minSdkVersion",
    r"\g<1>24",
    gradle,
)
if replacements == 0:
    gradle, replacements = re.subn(
        r"(minSdkVersion\s+)flutter\.minSdkVersion",
        r"\g<1>24",
        gradle,
    )
if replacements == 0 and not re.search(r"minSdk(?:Version)?\s*(?:=\s*|\s+)24\b", gradle):
    raise SystemExit("Could not set Android minSdk to 24; inspect the Flutter Gradle template.")
if "proguard-rules.pro" not in gradle:
    release_block = re.search(r"(?m)^(\s*)release\s*\{", gradle)
    if release_block is None:
        raise SystemExit("Could not locate the Android release build type.")
    indent = release_block.group(1) + "    "
    if build_file.suffix == ".kts":
        rules_line = 'proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")'
    else:
        rules_line = "proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'"
    gradle = gradle[: release_block.end()] + f"\n{indent}{rules_line}" + gradle[release_block.end() :]
# Les bibliothèques voyagent compressées : le téléchargement est bien plus léger.
if "useLegacyPackaging" not in gradle:
    block = "\n    packaging {\n        jniLibs {\n            useLegacyPackaging = true\n        }\n    }\n"
    gradle, added = re.subn(r"(?m)^android\s*\{", lambda m: m.group(0) + block, gradle, count=1)
    if added == 0:
        raise SystemExit("Could not locate the android block.")
build_file.write_text(gradle, encoding="utf-8")

rules = Path("android/app/proguard-rules.pro")
rules.write_text(
    "# Flutter WebRTC release keep rules\n"
    "-keep class com.cloudwebrtc.webrtc.** { *; }\n"
    "-keep class org.webrtc.** { *; }\n"
    "-keep class org.jni_zero.** { *; }\n"
    "-dontwarn org.jni_zero.JniZeroJni\n",
    encoding="utf-8",
)
