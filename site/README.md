# Site COLOMBE

Site statique responsive en français. Les cartes de téléchargement vérifient la présence des fichiers publiés et restent désactivées lorsqu’ils manquent.

## Publication

Le workflow de build compile Android et Windows, copie les deux fichiers dans site/downloads, puis publie le site sur GitHub Pages. Dans les paramètres du dépôt GitHub, choisir Settings > Pages > Build and deployment > Source: GitHub Actions. Lancer ensuite le workflow depuis main ou avec Actions > COLOMBE Android, Windows et site > Run workflow.

Le fichier Windows est une archive ZIP portable : extraire son contenu et lancer colombe.exe. Il n’est pas signé.
