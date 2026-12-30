"""Les sons d'appel de COLOMBE, calculés ici : aucun son n'est copié ailleurs.
Usage : python3 tool/sons/telephone.py assets/sons"""
import subprocess, sys
import numpy as np

R = 44100
def t(s): return np.arange(int(R * s)) / R
def soft(x, a=.008, b=.02):
    x = x.copy(); n, m = int(R * a), int(R * b)
    x[:n] *= np.linspace(0, 1, n); x[-m:] *= np.linspace(1, 0, m); return x
def tone(s, level=.32): return soft(level * (np.sin(2 * np.pi * 425 * t(s)) + .12 * np.sin(2 * np.pi * 850 * t(s))))
def quiet(s): return np.zeros(int(R * s))

def bell(length=2.0, tail=.5):
    """Un vrai téléphone : un marteau frappe deux cloches, 20 fois par seconde."""
    out = np.zeros(int(R * (length + tail)))
    chance = np.random.default_rng(7)
    parts = [(1, 1, .13), (2.01, .5, .09), (2.76, .4, .06), (4.1, .22, .035), (5.4, .14, .02)]
    for i in range(int(length * 20)):
        f, start = (1046.5, 1318.5)[i % 2], int(R * (i / 20 + chance.uniform(0, .0015)))
        x = t(.8)
        hit = sum(g * np.exp(-x / d) * np.sin(2 * np.pi * f * k * x) for k, g, d in parts)
        hit[:40] *= np.linspace(0, 1, 40)
        end = min(len(out), start + len(hit)); out[start:end] += hit[:end - start] * chance.uniform(.9, 1)
    out = np.tanh(out / np.abs(out).max() * 1.5)
    return soft(out / np.abs(out).max() * .85, .003, .2)

sounds = {
    'entrant': [bell(), quiet(1.5)],                                  # dring… dring…
    'sonne': [tone(1.5), quiet(3.5)],                                 # ça sonne chez l'autre
    'recherche': [tone(.09, .16), quiet(.11), tone(.09, .16), quiet(2.2)],  # on cherche le téléphone
    'fin': [tone(.22), quiet(.2), tone(.22), quiet(.2), tone(.22), quiet(.1)],
}
for name, parts in sounds.items():
    pcm = (np.concatenate(parts) * 32767).astype('<i2').tobytes()
    subprocess.run(['ffmpeg', '-y', '-v', 'error', '-f', 's16le', '-ar', str(R), '-ac', '1', '-i', '-', '-c:a', 'libmp3lame', '-b:a', '64k', f'{sys.argv[1]}/{name}.mp3'], input=pcm, check=True)
