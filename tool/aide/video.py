"""Fabrique les images et les petites vidéos des guides à partir des photos."""
import json
import math
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

OUT = Path(sys.argv[1])
SHOTS = Path("build/aide")
OUT.mkdir(parents=True, exist_ok=True)
W, H, FPS = 720, 1440, 30
PHONE = (62, 176, 596, 1247)  # x, y, largeur, hauteur
SCALE = PHONE[2] / 430
font = lambda size, weight: ImageFont.truetype(f"assets/fonts/Figtree-{weight}.ttf", size)

backdrop = Image.new("RGB", (W, H), "#090D18")
for row in range(420):
    k = (1 - row / 420) ** 2
    ImageDraw.Draw(backdrop).line((0, row, W, row), fill=(int(9 + 30 * k), int(13 + 24 * k), int(24 + 72 * k)))
mask = Image.new("L", (PHONE[2] * 2, PHONE[3] * 2), 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, PHONE[2] * 2 - 1, PHONE[3] * 2 - 1), 72, fill=255)
mask = mask.resize((PHONE[2], PHONE[3]), Image.LANCZOS)


def lines(draw, text, face, width):
    rows, row = [], ""
    for word in text.replace("« ", "«\u00a0").replace(" »", "\u00a0»").split(" "):
        trial = f"{row} {word}".strip()
        if draw.textlength(trial, font=face) <= width:
            row = trial
        else:
            rows.append(row)
            row = word
    return rows + [row]


def page(guide, number):
    step, count = guide["steps"][number], len(guide["steps"])
    image = backdrop.copy()
    draw = ImageDraw.Draw(image)
    draw.ellipse((40, 56, 104, 120), fill="#5B5BE8")
    draw.text((72, 88), str(number + 1), font=font(34, 800), fill="white", anchor="mm")
    # Deux lignes au plus, en restant grand autant que possible.
    for size in (33, 31, 29, 27, 25, 23):
        rows = lines(draw, step["text"], font(size, 700), 560)
        if len(rows) <= 2 or size == 23:
            break
    top = 88 - (len(rows) - 1) * size * 0.62
    for i, row in enumerate(rows):
        draw.text((126, top + i * size * 1.24), row, font=font(size, 700), fill="#F3F6FC", anchor="lm")
    for i in range(count):
        draw.rounded_rectangle((40 + i * 640 / count, 20, 40 + (i + 1) * 640 / count - 8, 26), 3, fill="#5CE1F2" if i <= number else "#2A3450")
    shot = Image.open(SHOTS / f"{guide['id']}-{number + 1}.png").convert("RGB").resize(PHONE[2:], Image.LANCZOS)
    draw.rounded_rectangle((PHONE[0] - 5, PHONE[1] - 5, PHONE[0] + PHONE[2] + 4, PHONE[1] + PHONE[3] + 4), 41, fill="#2A3450")
    image.paste(shot, PHONE[:2], mask)
    return image


def ring(image, tap, t):
    """Un doigt qui touche : t va de 0 à 1."""
    x, y = PHONE[0] + tap[0] * SCALE, PHONE[1] + tap[1] * SCALE
    big = 3
    r = 78
    box = Image.new("RGBA", (r * 2 * big, r * 2 * big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(box)
    c = r * big
    grow = (30 + 40 * t) * big
    draw.ellipse((c - grow, c - grow, c + grow, c + grow), outline=(255, 214, 92, int(255 * (1 - t * 0.75))), width=6 * big)
    dot = (26 - 6 * math.sin(math.pi * t)) * big
    draw.ellipse((c - dot, c - dot, c + dot, c + dot), fill=(255, 214, 92, 150), outline=(255, 255, 255, 255), width=3 * big)
    box = box.resize((r * 2, r * 2), Image.LANCZOS)
    result = image.copy()
    result.paste(box, (round(x - r), round(y - r)), box)
    return result


for guide in json.loads(Path("assets/guides.json").read_text(encoding="utf-8")):
    pages = [page(guide, i) for i in range(len(guide["steps"]))]
    for i, image in enumerate(pages):
        tap = guide["steps"][i].get("tap")
        still = ring(image, tap, 0.35) if tap else image
        still.resize((540, 1080), Image.LANCZOS).save(OUT / f"{guide['id']}-{i + 1}.webp", quality=80, method=6)
    target = OUT / f"{guide['id']}.mp4"
    encoder = subprocess.Popen(
        ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
         "-c:v", "libx264", "-preset", "veryfast", "-crf", "24", "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(target)],
        stdin=subprocess.PIPE,
    )
    write = lambda image, times=1: [encoder.stdin.write(data) for data in [image.tobytes()] for _ in range(times)]
    for i, image in enumerate(pages):
        words = len(guide["steps"][i]["text"].split())
        write(image, round(FPS * max(1.6, words * 0.24)))
        last = image
        tap = guide["steps"][i].get("tap")
        if tap:
            for turn in range(2):
                for k in range(20):
                    last = ring(image, tap, k / 19)
                    write(last)
        if i + 1 < len(pages):
            for k in range(1, 9):
                write(Image.blend(last, pages[i + 1], k / 9))
        else:
            write(image, FPS)
    encoder.stdin.close()
    if encoder.wait() != 0:
        raise SystemExit(f"Vidéo impossible : {guide['id']}")
    print("VIDEO", guide["id"], target.stat().st_size // 1024, "Ko")
