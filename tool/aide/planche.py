"""Une petite planche par guide dans le journal, pour vérifier d'un coup d'œil."""
import base64
import io
import json
import sys
from pathlib import Path

from PIL import Image

for guide in json.loads(Path("assets/guides.json").read_text(encoding="utf-8")):
    count = len(guide["steps"])
    sheet = Image.new("RGB", (count * 280, 560))
    for i in range(count):
        sheet.paste(Image.open(Path(sys.argv[1]) / f"{guide['id']}-{i + 1}.webp").convert("RGB").resize((276, 552)), (i * 280, 4))
    out = io.BytesIO()
    sheet.save(out, "JPEG", quality=60)
    data = base64.b64encode(out.getvalue()).decode()
    for k in range(0, len(data), 6000):
        print("IMG", f"aide_{guide['id']}", k // 6000, data[k : k + 6000])
