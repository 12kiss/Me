#!/usr/bin/env python3
"""Range le code du dépôt dans la base de l'IA du projet.

Chaque fichier de texte suivi par git est découpé en morceaux qui commencent, si possible,
au début d'une classe, d'une fonction, d'un titre ou d'une requête. Seuls les fichiers
modifiés sont envoyés. Aucun mot de passe : GitHub donne à l'action une carte d'identité
valable quelques minutes, que la fonction colombe-projet vérifie.

    python3 -I tool/rag/indexer.py --essai     montre le découpage, sans rien envoyer
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

# Augmenter ce nombre refait tout l'index : à changer quand le découpage change.
DECOUPAGE = "1"
CIBLE, MAXI = 1100, 1700

LANGUES = {
    "Dart": "dart", "SQL": "sql psql", "TypeScript": "ts tsx mts cts", "JavaScript": "js jsx mjs cjs",
    "Python": "py pyi pyw", "Kotlin": "kt kts", "Java": "java", "Swift": "swift", "Objective-C": "m mm",
    "C": "c h", "C++": "cpp cc cxx hpp hh hxx", "C#": "cs", "Go": "go", "Rust": "rs", "PHP": "php phtml", "Ruby": "rb rake gemspec",
    "Shell": "sh bash zsh", "PowerShell": "ps1 psm1", "Batch": "bat cmd", "HTML": "html htm xhtml", "CSS": "css scss sass less",
    "Vue": "vue", "Svelte": "svelte", "Astro": "astro", "Scala": "scala sc", "Groovy": "groovy gradle", "Lua": "lua", "Perl": "pl pm",
    "R": "r", "Julia": "jl", "Haskell": "hs", "Elixir": "ex exs", "Erlang": "erl hrl", "Clojure": "clj cljs edn", "F#": "fs fsx",
    "OCaml": "ml mli", "Zig": "zig", "Nim": "nim", "Visual Basic": "vb vbs bas", "Pascal": "pas dpr", "Fortran": "f90 f95 f03",
    "COBOL": "cob cbl", "MATLAB": "matlab", "Solidity": "sol", "GraphQL": "graphql gql", "Protobuf": "proto", "Terraform": "tf hcl",
    "CMake": "cmake", "Assembleur": "asm s", "GLSL": "glsl vert frag", "Markdown": "md mdx markdown", "Texte": "txt rst adoc tex",
    "YAML": "yml yaml", "JSON": "json jsonc json5 arb", "TOML": "toml", "XML": "xml plist xsd storyboard svg manifest rc",
    "Réglages": "ini cfg conf properties env.example pro metadata", "CSV": "csv tsv",
}
PAR_FIN = {fin: nom for nom, fins in LANGUES.items() for fin in fins.split()}
PAR_NOM = {"dockerfile": "Docker", "makefile": "Make", "gemfile": "Ruby", "podfile": "Ruby", "cmakelists.txt": "CMake", "gradlew": "Shell", "jenkinsfile": "Groovy"}

# Fabriqué par une machine, trop répétitif, ou secret : jamais envoyé.
EXCLUS = re.compile(
    r"(^|/)(node_modules|build|dist|vendor|\.dart_tool|\.git)/|^assets/(langues|emojis)/|guides\.json$|(^|/)(package-lock\.json|yarn\.lock|pnpm-lock\.yaml|pubspec\.lock|Podfile\.lock|Cargo\.lock)$"
    r"|\.min\.(js|css)$|\.svg$|(^|/)\.env($|\.(?!example))|\.(pem|key|p12|jks|keystore|crt|cer)$|(secret|credential|firebase-adminsdk|google-services|GoogleService)[^/]*\.(json|txt|plist|yaml|yml)$", re.I)
SECRET = re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY|\bsk-[A-Za-z0-9_-]{24,}|\bsb_secret_[A-Za-z0-9_-]{10,}|\bgh[pousr]_[A-Za-z0-9]{30,}|\bAKIA[0-9A-Z]{16}\b|\beyJ[A-Za-z0-9_-]{20,}\.eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}")

ESSAIS = [
    ("Comment un appel vidéo se reconnecte quand le réseau change ?", "call_pages"),
    ("Où est calculée la météo de Belle journée ?", "meteo"),
    ("où choisit-on le fond des discussions", "wallpaper"),
    ("who can publish a school report card", "school"),
    ("communauté : code d'invitation", "commun"),
]

MOTS = r"(?:export|default|declare|public|private|protected|internal|static|final|abstract|async|sealed|base|open|override|const|inline|virtual|extern|pub(?:\([a-z]+\))?|unsafe|partial|data|suspend|factory|external|late)"
DEBUT = re.compile(
    rf"^\s*(?:{MOTS}\s+)*(?:class|mixin|enum|extension|interface|struct|trait|impl|union|record|object|protocol|module|namespace|package|typedef|type|def|defp|defmodule|func|function|fun|fn|sub|proc|procedure|contract|message|service|resource)\b[\s*]+[A-Za-z_$][\w$]*"
    r"|^\s*(?:create|alter|drop|grant|revoke|insert\s+into|comment\s+on|do\s+\$)\b", re.I)
# « Type nom(…) { » ou « nom(…) => » : Dart, Java, C, C#…
APPEL = re.compile(rf"^\s{{0,4}}(?!(?:return|if|for|while|switch|else|await|throw|new|case|assert|catch|do)\b)(?:{MOTS}\s+)*(?:[\w<>\[\],?.:*& ]+\s+)?[*&]?[A-Za-z_$][\w$.]*\s*\([^;]*(?:\{{|=>|\)|,|\()\s*$")
CONST = re.compile(r"^(?:export\s+)?(?:const|let|var|final|static)\s+[\w<>\[\]?., ]*?([A-Za-z_$][\w$]*)\s*[:=]")
TITRE = re.compile(r"^#{1,6}\s+\S")
CLE = re.compile(r"^(?:\[+[^\]]+\]+|[A-Za-z0-9_.\"'-]+\s*:|\s{2}[A-Za-z0-9_.-]+:\s*$)")
BALISE = re.compile(r"^\s{0,6}<(?:section|article|header|footer|main|nav|aside|template|script|style|head|body|activity|service|application)\b", re.I)


def langue(chemin):
    nom = chemin.rsplit("/", 1)[-1].lower()
    if nom in PAR_NOM:
        return PAR_NOM[nom]
    if nom.startswith("dockerfile"):
        return "Docker"
    fin = nom.rsplit(".", 1)[-1] if "." in nom else ""
    # Une langue inconnue est quand même lue : elle est découpée par blocs.
    return PAR_FIN.get(fin) or (fin.upper()[:20] if fin and not nom.startswith(".") else "Texte")


def declaration(ligne, nom):
    """Le nom à afficher si cette ligne commence quelque chose, sinon None."""
    if nom in ("Markdown", "Texte"):
        return ligne.lstrip("# ").strip() if TITRE.match(ligne) else None
    if nom in ("YAML", "TOML", "Réglages"):
        return ligne.strip() if CLE.match(ligne) else None
    if nom in ("HTML", "XML", "Vue", "Svelte", "Astro") and BALISE.match(ligne):
        return ligne.strip()
    if DEBUT.match(ligne) or CONST.match(ligne) or (nom not in ("JSON", "CSV", "SQL", "Shell", "Python") and APPEL.match(ligne)):
        return ligne.strip().rstrip("{(=>, ")
    return None


def decouper(texte, chemin, nom):
    # Une ligne géante (essais, fichiers compactés) est coupée, avec son vrai numéro.
    lignes = []
    for n, brute in enumerate(texte.split("\n"), 1):
        brute = brute.rstrip()
        while len(brute) > MAXI:
            coupe = max(brute.rfind(" ", CIBLE, MAXI), brute.rfind(";", CIBLE, MAXI) + 1) or MAXI
            coupe = coupe if coupe > 0 else MAXI
            lignes.append((n, brute[:coupe]))
            brute = brute[coupe:]
        lignes.append((n, brute))
    noms = [declaration(l, nom) for _, l in lignes]
    marge = [len(l) - len(l.lstrip()) for _, l in lignes]

    def note(i):
        """Est-ce un bon endroit pour commencer un morceau ?"""
        avant = lignes[i - 1][1].strip()
        # Le commentaire reste avec ce qu'il explique.
        if avant.startswith(("///", "//", "#", "--", "*", "/*", "@", '"""')) and nom != "Markdown":
            return 0
        points = 3 if not avant else 0
        j = i
        while j < len(lignes) - 1 and j < i + 8 and lignes[j][1].strip().startswith(("///", "//", "--", "@", "/*", "*")):
            j += 1
        if noms[j]:
            points += 7 - min(marge[j], 6)
        if avant in ("}", "};", ");", "$$;", "});"):
            points += 2
        return points

    morceaux, debut = [], 0
    while debut < len(lignes):
        taille, fin = 0, debut
        while fin < len(lignes) and (fin == debut or taille + len(lignes[fin][1]) + 1 <= MAXI):
            taille += len(lignes[fin][1]) + 1
            fin += 1
        if fin < len(lignes):
            passe, choix, meilleur = 0, fin, -1
            for i in range(debut + 1, fin + 1):
                passe += len(lignes[i - 1][1]) + 1
                if passe >= CIBLE * .4 and (valeur := note(i) * 10 + passe * 12 // MAXI) >= meilleur:
                    choix, meilleur = i, valeur
            fin = choix
        corps = "\n".join(l for _, l in lignes[debut:fin]).strip("\n")
        if len(corps.strip()) >= 12:
            # Le titre dit où l'on est : la classe, puis la première fonction du morceau.
            dessus = next((noms[i] for i in range(debut, -1, -1) if noms[i] and marge[i] == 0), None)
            dedans = next((noms[i] for i in range(debut, fin) if noms[i]), None)
            titre = " › ".join(dict.fromkeys(x[:140] for x in (dessus, dedans) if x))
            morceaux.append({"start": lignes[debut][0], "end": lignes[fin - 1][0], "title": f"{chemin}" + (f" › {titre}" if titre else ""), "body": corps})
        debut = fin
    return morceaux


def fichiers():
    for chemin in subprocess.run(["git", "ls-files", "-z"], capture_output=True, check=True).stdout.decode().split("\0"):
        if not chemin or EXCLUS.search(chemin) or os.path.islink(chemin) or not os.path.isfile(chemin):
            continue
        with open(chemin, "rb") as f:
            brut = f.read(1_500_001)
        if not brut.strip() or len(brut) > 1_500_000 or b"\0" in brut[:8000]:
            continue
        try:
            texte = brut.decode("utf-8")
        except UnicodeDecodeError:
            continue
        if SECRET.search(texte):
            print(f"Ignoré, ressemble à un secret : {chemin}")
            continue
        yield chemin, texte


class Porte:
    """La fonction colombe-projet, avec la carte d'identité donnée par GitHub."""

    def __init__(self):
        self.adresse, self.jeton, self.quand = os.environ["COLOMBE_PROJET_URL"], "", 0.0

    def carte(self):
        if time.time() - self.quand > 200:
            demande = urllib.request.Request(os.environ["ACTIONS_ID_TOKEN_REQUEST_URL"] + "&audience=colombe-projet",
                                             headers={"Authorization": "Bearer " + os.environ["ACTIONS_ID_TOKEN_REQUEST_TOKEN"]})
            with urllib.request.urlopen(demande, timeout=30) as r:
                self.jeton, self.quand = json.load(r)["value"], time.time()
        return self.jeton

    def demander(self, action, **reste):
        corps = json.dumps({"action": action, **reste}).encode()
        for essai in range(6):
            try:
                with urllib.request.urlopen(urllib.request.Request(self.adresse, corps, {"Content-Type": "application/json", "Authorization": "Bearer " + self.carte()}), timeout=120) as r:
                    return json.load(r)
            except urllib.error.HTTPError as e:
                detail = e.read()[:300]
                if e.code in (400, 401, 403) or essai == 5:
                    sys.exit(f"{action} refusé : {e.code} {detail}")
                raison = e.code
            except (urllib.error.URLError, TimeoutError, ConnectionError) as e:
                if essai == 5:
                    sys.exit(f"{action} impossible : {e}")
                raison = e
            print(f"{action} : nouvel essai ({raison})")
            time.sleep(2 * 2 ** essai)


class Sens:
    """Le modèle gte-small, sur la machine de GitHub : le même que celui de Supabase pour les questions."""

    def __init__(self):
        import numpy
        import onnxruntime
        from tokenizers import Tokenizer

        base = "https://huggingface.co/Supabase/gte-small/resolve/main/"
        for nom in ("tokenizer.json", "onnx/model_quantized.onnx"):
            urllib.request.urlretrieve(base + nom, "/tmp/" + nom.rsplit("/", 1)[-1])
        self.np, self.mots = numpy, Tokenizer.from_file("/tmp/tokenizer.json")
        self.modele = onnxruntime.InferenceSession("/tmp/model_quantized.onnx", providers=["CPUExecutionProvider"])
        self.entrees = {e.name for e in self.modele.get_inputs()}

    def vecteurs(self, textes):
        np = self.np
        # 512 mots au plus, en gardant le signe de fin.
        lus = [i if len(i) <= 512 else i[:511] + i[-1:] for i in (self.mots.encode(t[:4000]).ids for t in textes)]
        long = max(map(len, lus))
        masque = np.array([[1] * len(i) + [0] * (long - len(i)) for i in lus], dtype=np.int64)
        tout = {"input_ids": np.array([i + [0] * (long - len(i)) for i in lus], dtype=np.int64), "attention_mask": masque, "token_type_ids": np.zeros_like(masque)}
        sortie = self.modele.run(None, {k: v for k, v in tout.items() if k in self.entrees})[0]
        moyenne = (sortie * masque[..., None]).sum(1) / masque.sum(1, keepdims=True)
        return moyenne / np.linalg.norm(moyenne, axis=1, keepdims=True)


def main():
    tout = {c: (langue(c), hashlib.sha256((DECOUPAGE + t).encode()).hexdigest()[:40], t) for c, t in fichiers()}
    if "--essai" in sys.argv:
        total, langues = 0, {}
        for chemin, (nom, _, texte) in tout.items():
            morceaux = decouper(texte, chemin, nom)
            total += len(morceaux)
            langues[nom] = langues.get(nom, 0) + 1
            assert all(0 < len(m["body"]) <= 6000 and m["end"] >= m["start"] for m in morceaux), chemin
            if chemin in sys.argv:
                for m in morceaux:
                    print(f"--- {m['start']}-{m['end']} {len(m['body'])} {m['title']}")
        print(f"{len(tout)} fichiers, {total} morceaux, {langues}")
        return
    porte = Porte()
    connu = porte.demander("known")["files"]
    lot, poids, envoyes = [], 0, 0
    for chemin, (nom, empreinte, texte) in tout.items():
        if connu.get(chemin) == empreinte:
            continue
        morceaux = decouper(texte, chemin, nom)
        if not morceaux:
            continue
        lot.append({"path": chemin, "language": nom, "hash": empreinte, "chunks": morceaux})
        poids += len(texte)
        envoyes += 1
        if poids > 250_000 or len(lot) >= 20:
            porte.demander("put", files=lot)
            lot, poids = [], 0
    if lot:
        porte.demander("put", files=lot)
    oublies = porte.demander("finish", paths=list(tout))["removed"]
    print(f"{len(tout)} fichiers, {envoyes} modifiés, {oublies} oubliés")
    sens = None
    for tour in range(2000):
        lot = porte.demander("pending")["rows"]
        if not lot:
            break
        sens = sens or Sens()
        reste = porte.demander("vectors", rows=[
            {"id": r["id"], "hash": r["hash"], "v": json.dumps([round(float(x), 5) for x in v])}
            for r, v in zip(lot, sens.vecteurs([r["content"] for r in lot]))])["pending"]
        if tour % 10 == 0:
            print(f"Encore {reste} morceaux", flush=True)
    else:
        sys.exit("Des morceaux attendent encore")
    # Une vraie recherche, comme celle de la direction : la question passe par Supabase.
    for question, attendu in ESSAIS:
        trouves = [r["path"] for r in porte.demander("search", text=question)["rows"]]
        print("OK   " if any(attendu in t for t in trouves[:6]) else "AUTRE", question, "→", ", ".join(dict.fromkeys(trouves[:6])))
    print("L'IA du projet connaît tout le code.")


if __name__ == "__main__":
    main()
