"""Range les écrans du site en WebP. Avec « planche », les montre aussi dans le journal."""
import base64
import io
import sys
from pathlib import Path

from PIL import Image

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
names = []
for source in sorted(Path("build/ecrans").glob("*.png")):
    image = Image.open(source).convert("RGB")
    if source.stem.startswith("essai"):
        names.append((source.stem, image))
        continue
    image.save(out / f"{source.stem}.webp", quality=80, method=6)
    names.append((source.stem, image))
assert len(names) >= 27, f"Écrans manquants : {len(names)}"
if "planche" in sys.argv:
    for name, image in names:
        image.thumbnail((640, 560))
        data = io.BytesIO()
        image.save(data, "JPEG", quality=55)
        text = base64.b64encode(data.getvalue()).decode()
        for i in range(0, len(text), 6000):
            print("IMG", f"site_{name}", i // 6000, text[i : i + 6000])
