"""Prépare les emojis animés Noto (Google, CC BY 4.0) en petits WebP pour le site.

Utilisation : python3 -I tool/gif/monde.py site/gif   (demande Pillow)
"""
import concurrent.futures as cf
import io
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

from PIL import Image, ImageSequence

CHOIX = """😀 😃 😄 😁 😆 😅 🤣 😂 🙂 🙃 😉 😊 😇 🥰 😍 🤩 😘 😗 😚 😙 🥲 😋 😛 😜 🤪 😝 🤑 🤗 🤭 🫢 🫣 🤫 🤔 🫡 🤐 🤨 😐 😑 😶 😏 😒 🙄 😬 😮‍💨 😌 😔 😪 🤤 😴 😷 🤒 🤕 🤢 🤧 🥵 🥶 🥴 😵 🤯 🤠 🥳 🥸 😎 🤓 🧐
😕 😟 🙁 😮 😯 😲 😳 🥺 🥹 😦 😧 😨 😰 😥 😢 😭 😱 😖 😣 😞 😓 😩 😫 🥱 😤 😡 😠 💩 🤡 👻 👽 🤖 😺 😻 🙈 🙉 🙊 💌 💘 💝 💖 💗 💓 💞 💕 💔 ❤️‍🔥 ❤️ 🧡 💛 💚 💙 💜 🤎 🖤 🤍 💯 💥 💫 💦 💨
👋 👌 ✌️ 🤞 🤟 🤘 🤙 👍 👎 ✊ 👊 👏 🙌 🫶 👐 🤝 🙏 💪 👀 🧠 🌹 🌻 🍀 🌱 🌍 🌈 ☀️ 🌙 ⭐ 🌟 ⚡ 🔥 ❄️ 🐶 🐱 🦁 🐯 🐘 🐢 🐍 🦋 🐝 🕊️ 🦅 🐔 🐟 🐬 🐳 🦀 🍅 🍓 🍒 🎂 🍿 ☕ 🍻 🥂 🍾
🎉 🎊 🎈 🎁 🎄 🎆 🏆 🥇 ⚽ 🏀 🎯 🎵 🎶 🎤 🎸 🥁 🎻 🎓 📚 ✏️ 💡 🔔 📣 💰 💎 🚀 ✈️ 🚗 🚲 ⏰ ✅ ❌ ❓ ❗ ♻️""".split()


def code(emoji):
    return "_".join(f"{ord(c):x}" for c in emoji)


def lire(nom):
    # Certains fichiers portent le signe « en couleur » (fe0f), d'autres non.
    for essai in dict.fromkeys((nom, nom.replace("_fe0f", ""), nom + "_fe0f")):
        try:
            with urllib.request.urlopen(f"https://fonts.gstatic.com/s/e/notoemoji/latest/{essai}/512.webp", timeout=60) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code != 404:
                raise
    return None


def petit(brut):
    source = Image.open(io.BytesIO(brut))
    images, temps = [], []
    for image in ImageSequence.Iterator(source):
        duree = image.info.get("duration", 33)
        # Quinze images par seconde suffisent : le mouvement reste fluide, le fichier est bien plus léger.
        if images and temps[-1] < 60:
            temps[-1] += duree
            continue
        images.append(image.convert("RGBA").resize((144, 144), Image.LANCZOS))
        temps.append(duree)
    sortie = io.BytesIO()
    images[0].save(sortie, "WEBP", save_all=True, append_images=images[1:], duration=temps, loop=0, quality=48, method=6, alpha_quality=55)
    return sortie.getvalue(), len(images)


def faire(emoji):
    brut = lire(code(emoji))
    if brut is None:
        return emoji, None
    fini, nombre = petit(brut)
    return emoji, (len(brut), fini, nombre)


def main():
    dossier = Path(sys.argv[1])
    dossier.mkdir(parents=True, exist_ok=True)
    garde, total = [], 0
    with cf.ProcessPoolExecutor() as equipe:
        for emoji, resultat in equipe.map(faire, dict.fromkeys(CHOIX)):
            if resultat is None or resultat[2] < 3:
                print("absent", emoji)
                continue
            avant, fini, nombre = resultat
            (dossier / f"{code(emoji)}.webp").write_bytes(fini)
            garde.append(emoji)
            total += len(fini)
            print(emoji, nombre, avant // 1024, "→", len(fini) // 1024, "Ko")
    (dossier / "liste.json").write_text(json.dumps(garde, ensure_ascii=False), encoding="utf-8")
    (dossier / "LICENCE.txt").write_text(
        "Emojis animés : Noto Emoji Animation, Google, licence CC BY 4.0\nhttps://creativecommons.org/licenses/by/4.0/\n"
        "Modifiés pour COLOMBE : taille réduite et moins d'images par seconde.\n", encoding="utf-8")
    print(len(garde), "animations,", total // 1024, "Ko")


if __name__ == "__main__":
    main()
