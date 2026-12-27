"""Fabrique assets/emojis/emojis.json à partir du paquet npm emojibase-data (MIT, noms français d'Unicode CLDR).

Usage : npm pack emojibase-data ; tar xzf ... ; python3 -I tool/emojis/creer.py package/fr/data.json
Chaque ligne : [emoji, noms pour chercher, version, les cinq peaux si elles existent].
Aucune image : chaque appareil dessine les emojis avec ses propres lettres.
"""
import json
import sys

names = {0: 'Visages', 1: 'Personnes', 3: 'Animaux et nature', 4: 'Nourriture', 5: 'Voyages et lieux',
         6: 'Activités', 7: 'Objets', 8: 'Symboles', 9: 'Drapeaux'}
groups = {g: [] for g in names}
for e in sorted(json.load(open(sys.argv[1], encoding='utf-8')), key=lambda e: e.get('order', 0)):
    if e.get('group') not in groups:
        continue
    words = [e['label'], *[t for t in e.get('tags', []) if t not in e['label']]]
    row = [e['emoji'], ', '.join(words).replace('\u202f', ''), e['version']]
    skins = [s['emoji'] for s in e.get('skins', []) if isinstance(s.get('tone'), int)]
    if len(skins) == 5:
        row.append(skins)
    groups[e['group']].append(row)
with open('assets/emojis/emojis.json', 'w', encoding='utf-8') as out:
    json.dump([{'name': names[g], 'emojis': rows} for g, rows in groups.items()], out, ensure_ascii=False, separators=(',', ':'))
print({names[g]: len(r) for g, r in groups.items()}, sum(1 + 5 * (len(x) == 4) for r in groups.values() for x in r))
