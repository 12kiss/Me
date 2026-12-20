"""Generate web icons from the approved COLOMBE artwork (requires Pillow)."""
from pathlib import Path
from PIL import Image, ImageOps

root = Path(__file__).resolve().parents[1]
source = Image.open(root / "assets/colombe_icon.png").convert("RGBA")
for name, size in [("Icon-192.png", 192), ("Icon-512.png", 512),
                   ("Icon-maskable-192.png", 192), ("Icon-maskable-512.png", 512)]:
    image = ImageOps.contain(source, (size, size), Image.Resampling.LANCZOS)
    if "maskable" in name:
        canvas = Image.new("RGBA", (size, size), "#102B63")
        image = ImageOps.contain(image, (int(size * .75), int(size * .75)), Image.Resampling.LANCZOS)
        canvas.alpha_composite(image, ((size-image.width)//2, (size-image.height)//2))
        image = canvas
    image.save(root / "web/icons" / name)
ImageOps.contain(source, (32, 32), Image.Resampling.LANCZOS).save(root / "web/favicon.png")
