from __future__ import annotations

import base64
import binascii
import os
import re
from pathlib import Path


SECRET_NAMES = (
    "COLOMBE_ANDROID_KEYSTORE_BASE64",
    "COLOMBE_ANDROID_STORE_PASSWORD",
    "COLOMBE_ANDROID_KEY_ALIAS",
    "COLOMBE_ANDROID_KEY_PASSWORD",
)


def main() -> None:
    values = {name: os.environ.get(name, "") for name in SECRET_NAMES}
    configured = [bool(value) for value in values.values()]
    if not any(configured):
        print(
            "::warning::No permanent Android signing key is configured. "
            "The generated APK will use Flutter's default signing configuration."
        )
        return
    if not all(configured):
        missing = [name for name, value in values.items() if not value]
        raise SystemExit("Missing required Android signing secrets: " + ", ".join(missing))

    app_dir = Path("android/app")
    if not app_dir.is_dir():
        raise SystemExit("Android project not found; run flutter create first.")

    keystore = app_dir / "colombe-upload-keystore.jks"
    try:
        keystore.write_bytes(
            base64.b64decode(values["COLOMBE_ANDROID_KEYSTORE_BASE64"], validate=True)
        )
    except (binascii.Error, ValueError) as error:
        raise SystemExit("COLOMBE_ANDROID_KEYSTORE_BASE64 is not valid base64.") from error

    properties = Path("android/key.properties")
    properties.write_text(
        "\n".join(
            [
                "storePassword=" + values["COLOMBE_ANDROID_STORE_PASSWORD"],
                "keyPassword=" + values["COLOMBE_ANDROID_KEY_PASSWORD"],
                "keyAlias=" + values["COLOMBE_ANDROID_KEY_ALIAS"],
                "storeFile=app/colombe-upload-keystore.jks",
                "",
            ]
        ),
        encoding="utf-8",
    )

    kotlin_gradle = app_dir / "build.gradle.kts"
    groovy_gradle = app_dir / "build.gradle"
    gradle_file = kotlin_gradle if kotlin_gradle.exists() else groovy_gradle
    if not gradle_file.exists():
        raise SystemExit("Android app Gradle file not found.")

    gradle = gradle_file.read_text(encoding="utf-8")
    if gradle_file.suffix == ".kts":
        gradle = configure_kotlin_gradle(gradle)
    else:
        gradle = configure_groovy_gradle(gradle)
    gradle_file.write_text(gradle, encoding="utf-8")


def configure_kotlin_gradle(gradle: str) -> str:
    if "colombeSigningProperties" not in gradle:
        android_block = re.search(r"(?m)^android\s*\{", gradle)
        if android_block is None:
            raise SystemExit("Could not locate the Android Gradle configuration.")
        declarations = (
            'val colombeSigningProperties = java.util.Properties()\n'
            'val colombeSigningPropertiesFile = rootProject.file("key.properties")\n'
            "if (colombeSigningPropertiesFile.exists()) {\n"
            "    colombeSigningProperties.load(colombeSigningPropertiesFile.inputStream())\n"
            "}\n\n"
        )
        gradle = gradle[: android_block.start()] + declarations + gradle[android_block.start() :]

    build_types = re.search(r"(?m)^(\s*)buildTypes\s*\{", gradle)
    if build_types is None:
        raise SystemExit("Could not locate Android release build types.")
    indent = build_types.group(1)
    signing_block = (
        indent
        + 'signingConfigs {\n'
        + indent
        + '    create("colombeRelease") {\n'
        + indent
        + '        keyAlias = colombeSigningProperties["keyAlias"] as String\n'
        + indent
        + '        keyPassword = colombeSigningProperties["keyPassword"] as String\n'
        + indent
        + '        storeFile = file(colombeSigningProperties["storeFile"] as String)\n'
        + indent
        + '        storePassword = colombeSigningProperties["storePassword"] as String\n'
        + indent
        + '    }\n'
        + indent
        + '}\n'
    )
    if 'create("colombeRelease")' not in gradle:
        gradle = gradle[: build_types.start()] + signing_block + gradle[build_types.start() :]

    gradle, replacements = re.subn(
        r'(?m)^(\s*)signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
        r'\1signingConfig = signingConfigs.getByName("colombeRelease")',
        gradle,
        count=1,
    )
    if replacements != 1:
        raise SystemExit("Could not replace Flutter's default Android release signing config.")
    return gradle


def configure_groovy_gradle(gradle: str) -> str:
    if "colombeSigningProperties" not in gradle:
        android_block = re.search(r"(?m)^android\s*\{", gradle)
        if android_block is None:
            raise SystemExit("Could not locate the Android Gradle configuration.")
        declarations = (
            "def colombeSigningProperties = new Properties()\n"
            'def colombeSigningPropertiesFile = rootProject.file("key.properties")\n'
            "if (colombeSigningPropertiesFile.exists()) {\n"
            "    colombeSigningProperties.load(new FileInputStream(colombeSigningPropertiesFile))\n"
            "}\n\n"
        )
        gradle = gradle[: android_block.start()] + declarations + gradle[android_block.start() :]

    build_types = re.search(r"(?m)^(\s*)buildTypes\s*\{", gradle)
    if build_types is None:
        raise SystemExit("Could not locate Android release build types.")
    indent = build_types.group(1)
    signing_block = (
        indent
        + "signingConfigs {\n"
        + indent
        + "    colombeRelease {\n"
        + indent
        + "        keyAlias colombeSigningProperties['keyAlias']\n"
        + indent
        + "        keyPassword colombeSigningProperties['keyPassword']\n"
        + indent
        + "        storeFile file(colombeSigningProperties['storeFile'])\n"
        + indent
        + "        storePassword colombeSigningProperties['storePassword']\n"
        + indent
        + "    }\n"
        + indent
        + "}\n"
    )
    if "colombeRelease" not in gradle:
        gradle = gradle[: build_types.start()] + signing_block + gradle[build_types.start() :]

    gradle, replacements = re.subn(
        r"(?m)^(\s*)signingConfig\s+signingConfigs\.debug",
        r"\1signingConfig signingConfigs.colombeRelease",
        gradle,
        count=1,
    )
    if replacements != 1:
        gradle, replacements = re.subn(
            r'(?m)^(\s*)signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
            r'\1signingConfig = signingConfigs.getByName("colombeRelease")',
            gradle,
            count=1,
        )
    if replacements != 1:
        raise SystemExit("Could not replace Flutter's default Android release signing config.")
    return gradle


if __name__ == "__main__":
    main()
