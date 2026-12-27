from __future__ import annotations

import hashlib
import json
import re
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOWNLOADS = ROOT / "site" / "downloads"


def describe(path: Path, relative: str) -> dict[str, object]:
    if not path.is_file():
        return {"available": False, "path": relative, "size_bytes": None, "sha256": None}
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return {
        "available": True,
        "path": relative,
        "size_bytes": path.stat().st_size,
        "sha256": digest.hexdigest(),
    }


version_file = ROOT / "pubspec.yaml"
version_match = re.search(r"(?m)^version:\s*([^\s+#]+)", version_file.read_text(encoding="utf-8"))
version = version_match.group(1).split("+", 1)[0] if version_match else "0.1.0"
# Le numéro de fabrication décide si une application installée est plus ancienne.
build_match = re.search(r"(?m)^version:\s*[^\s+#]+\+(\d+)", version_file.read_text(encoding="utf-8"))
manifest = {
    "product": "COLOMBE",
    "version": version,
    "build": int(build_match.group(1)) if build_match else None,
    "generated_at": datetime.now(timezone.utc).isoformat(),
    "downloads": {
        "android": describe(DOWNLOADS / "android" / "COLOMBE.apk", "downloads/android/COLOMBE.apk"),
        "android_arm64": describe(DOWNLOADS / "android" / "COLOMBE-arm64-v8a.apk", "downloads/android/COLOMBE-arm64-v8a.apk"),
        "android_arm": describe(DOWNLOADS / "android" / "COLOMBE-armeabi-v7a.apk", "downloads/android/COLOMBE-armeabi-v7a.apk"),
        "windows": describe(DOWNLOADS / "windows" / "COLOMBE-Windows.zip", "downloads/windows/COLOMBE-Windows.zip"),
    },
}
DOWNLOADS.mkdir(parents=True, exist_ok=True)
serialized = json.dumps(manifest, ensure_ascii=False, indent=2)
(DOWNLOADS / "manifest.json").write_text(serialized + "\n", encoding="utf-8")
(DOWNLOADS / "manifest.js").write_text(
    "window.COLOMBE_RELEASE = " + json.dumps(manifest, ensure_ascii=False) + ";\n",
    encoding="utf-8",
)

