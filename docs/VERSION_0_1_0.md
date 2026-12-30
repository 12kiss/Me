# COLOMBE 0.1.0 (fabrication 15)

Nouveau départ de la numérotation, demandé le 24 décembre 2026. Cette version contient tout le travail de 0.1.10 et des essais 0.2.0 et 0.2.1.
Le numéro de fabrication (après le signe + dans `pubspec.yaml`) doit augmenter à chaque livraison. Le fichier `downloads/manifest.json` du site doit contenir ce numéro dans `build`, sinon aucune mise à jour n’est proposée.

## Compte, messages et groupes

### Ajouté

- Mon compte : nom, nom d’utilisateur, e-mail, mot de passe, pays, appareils connectés, personnes bloquées, confidentialité, copie des données, pause et suppression.
- Suppression : identité vérifiée, 30 jours pour annuler, puis effacement par `colombe-purge-comptes`.
- Messages : répondre, copier, réagir, modifier pendant 15 minutes, supprimer pour tous pendant 48 heures.
- Discussions privées : « Lu », « en ligne », « vu à », « écrit… ». Une seule discussion par paire de personnes.
- Groupes : création, responsables, ajout, retrait, départ. On ajoute seulement des personnes avec qui l’on parle déjà.
- Console : connectés, pays et activité des enseignants, mis à jour chaque minute.
- COLOMBE IA : règle des devoirs, suite de la conversation, protection des mineurs.

### Ordre de mise en service

1. Appliquer `backend/migrations/20261224_compte_messages_groupes.sql`.
2. Déployer `colombe-ai`, puis `colombe-purge-comptes` avec `verify_jwt = false`.
3. Créer le secret `COLOMBE_CRON_SECRET` (32 caractères ou plus) et une tâche quotidienne qui appelle `colombe-purge-comptes` avec l’en-tête `x-colombe-cron`.
4. Installer l’application. La version 0.1.10 continue de fonctionner avec la base mise à jour.

### À savoir

- Un compte effacé garde une ligne technique sans nom ni adresse, pour les bulletins et les anciens messages. Elle compte dans la limite des 1 000 comptes.
- L’école garde le nom de l’élève dans `school_memberships.registry_name`.
- Le dernier administrateur d’une école doit nommer un remplaçant avant de supprimer son compte.
- Les messages ne sont pas chiffrés de bout en bout.

### Reste à faire

Messages vocaux et photos dans la discussion, statuts de 24 heures, rôle parent, notifications, connexion par numéro, paiements réels, traductions complètes.

## Protection des élèves

- Les membres d’une même école se parlent directement.
- Une autre personne envoie une demande de 200 caractères, sans lien ni numéro. Elle est acceptée, refusée ou signalée. Un refus n’est pas annoncé.
- Au plus 10 demandes par jour, et une seule tous les 30 jours vers la même personne.
- Chacun peut refuser toutes les demandes d’inconnus dans Mon compte.
- On trouve un inconnu seulement avec son nom d’utilisateur exact. La liste de tous les comptes n’est plus lisible.
- Le « Groupe COLOMBE » sert aux annonces de la direction. Ses membres ne se voient plus entre eux.
- Une personne bloquée ne peut plus appeler.

Appliquer `backend/migrations/20261224_protection_contacts.sql` avant d’installer l’application.

Limite connue : deux personnes ajoutées au même groupe par un contact commun peuvent y échanger sans demande.

## Version 0.1.1 : photos et messages vocaux

- Vocal de 5 minutes au plus, avec forme du son, vitesse ×1, ×1,5, ×2.
- Photo réduite à 1600 points, sans lieu de prise de vue ni autre information cachée, avec légende.
- Les fichiers sont gardés dans l’appareil de chacun. Le serveur garde une copie de passage, effacée 48 heures après l’envoi si tout le monde l’a reçue, et dans tous les cas après 30 jours. L’effacement se fait quand l’expéditeur ouvre l’application.
- Un message supprimé pour tous retire le fichier du serveur et des appareils.
- Un message peut être signalé à la direction.
- Limite de 100 Mo par personne et par jour. Android 7 au minimum.

Appliquer `backend/migrations/20261224_photos_vocaux.sql` avant d’installer cette version.

## Version 0.1.2 : rôle parent

- Le parent choisit l’école, écrit le nom de son enfant et son lien avec lui. La direction vérifie son identité, puis choisit le vrai élève. Avant cette validation, il ne voit rien.
- Il voit pour son enfant : présences, devoirs, notes, prochain cours, annonces et bulletins publiés. Il peut justifier une absence et signer un bulletin.
- Il ne voit ni les autres élèves, ni les brouillons, ni la discussion de classe, ni les messages privés de son enfant.
- Il écrit directement à la direction, aux enseignants de son enfant et à son enfant. Pour toute autre personne, une demande est nécessaire.
- L’élève et ses enseignants voient quels parents sont reliés. La direction ou le parent peut retirer le lien.
- Un bulletin modifié doit être signé de nouveau. Une justification changée par l’école n’est plus marquée « par le parent ».
- Un enseignant ou un administrateur peut suivre son enfant sans perdre son rôle.
- Migration à appliquer avant l’installation : `backend/migrations/20261224_role_parent.sql`.

## Version 0.1.3 : créer une école en trois étapes

- Établissements > Créer un établissement : l’école, le directeur choisi par son nom, puis l’année, les classes et les matières.
- Les classes, matières et dates sont des propositions. Chaque école les adapte.
- Réservé à la direction de COLOMBE, avec la double vérification. Tout est créé en une fois ; renvoyer la demande ne crée pas de doublon.
- Les dates se choisissent dans un calendrier, partout dans l’espace école.
- L’activation de la double vérification est guidée, avec copie de la clé.
- Migration à appliquer avant l’installation : `backend/migrations/20261224_creation_ecole.sql`.

## Version 0.1.4 : notifications et frais scolaires

- Centre de notifications (cloche), réglages par type, texte des messages masquable, discussion mise en silence, essai.
- Messages privés, groupes et classes ; devoirs, cours, documents, annonces ; changements de date ; absences, bulletins, corrections ; frais ; agenda ; demandes et réunions.
- Rappels programmés dans l’appareil : cours 15 minutes avant, devoir 24 heures et 2 heures avant, agenda 30 minutes avant, frais 3 jours avant, le jour même et le lendemain.
- Application fermée : Android vérifie environ toutes les 15 minutes. Sous Windows, l’application doit rester ouverte. Dans un navigateur, seulement le centre de notifications.
- L’appareil utilise un jeton à lui, gardé en empreinte sur le serveur et lié à la session. `colombe_device_sync` et `colombe_forget_device` sont les deux seules fonctions ouvertes sans connexion ; elles exigent ce jeton.
- Des notifications immédiates et la sonnerie des appels application fermée demandent un projet Firebase.
- Frais scolaires : la direction demande un frais, note les paiements reçus et peut les annuler. Rien ne s’efface. L’argent ne passe pas par COLOMBE. Le parent est prévenu ; l’élève seulement s’il n’a pas de parent relié.
- Migration à appliquer avant l’installation : `backend/migrations/20261224_notifications.sql`.

## Version 0.1.5 : réveil immédiat et appels

- Firebase réveille l’appareil, qui demande ensuite le contenu à COLOMBE. Le message envoyé à Google ne contient ni nom ni texte.
- Un appel sonne même si COLOMBE est fermée. Le serveur le garde environ une minute. Sans réponse : « Appel manqué ».
- La personne appelée voit maintenant le nom de l’appelant.
- Sans services Google, la vérification tous les quarts d’heure continue.
- À mettre en service avant l’installation : `backend/migrations/20261224_push_appels.sql`, `20261224_push_claim_condition.sql`, puis la fonction `colombe-push` avec `verify_jwt = false`. Son corps est ignoré : l’appeler ne fait que vider la file des réveils. Le secret `FIREBASE_SERVICE_ACCOUNT` est gardé dans Supabase.

## Version 0.2.0 : style de la simulation et statuts

- Un seul style, celui de la simulation : fond nuit, cartes en couleur, avatars cerclés, barre avec la colombe. Les trois anciens thèmes sont retirés.
- Statuts de 24 heures : texte, photo, musique, voix. 10 Mo par fichier, 30 par jour. Visibles par les personnes avec qui une discussion privée existe.
- Réactions, liste des vues, suppression, signalement. Un compte en pause ou bloqué ne montre plus ses statuts.
- Les fichiers finis sont effacés quand leur auteur rouvre l’application. Ils sont illisibles pour les autres dès 24 heures.
- Pas encore : statut vidéo, connexion par numéro, connexion Google, Apple, Microsoft ou Facebook.

## Version 0.3.0 : tous les écrans possibles de la simulation

- Élève : tableau de bord, devoirs filtrés, présences avec calendrier, cours de la semaine, bulletin.
- Enseignant et direction : espace en tuiles, fiche élève, fiche professeur, personnel, copies à corriger.
- Profil d'un contact, appel audio, lever la main en réunion, verrou à 6 chiffres, aide, rôles.
- Barre d'ordinateur identique à la simulation.
- Retirés de l'affichage : page Outils, bibliothèque générale, agenda personnel, fichiers hors connexion, les 12 avatars dessinés, le message de disponibilité. Aucune donnée n'est effacée.
- Restent à faire, car ils dépendent d'un service extérieur : connexion par numéro, Google, Apple, Microsoft, Facebook ; M-Pesa, Airtel, Visa ; statut vidéo ; IA vocale ; transcription ; tableau partagé, sondages et sous-salles.

## Version 0.3.1 : corrections

- Double vérification : un premier essai non terminé bloquait les suivants. Il est effacé avant d'en créer un nouveau. QR code dessiné dans l'application.
- Verrou : il couvre maintenant toutes les pages ouvertes.
- Cours, devoirs et tableau : relus à chaque ouverture.
- Web : la nouvelle version est chargée dès l'ouverture.
- Messages, Statuts, École et Profil suivent les quatre écrans de référence de David. Page Outils remise.

## Version 0.3.3 : messages complets, assistant qui parle, école redessinée

- Messages : envoi immédiat, glisser pour répondre, transfert, brouillons, épingles, suppression pour soi, sondages, message reçu, texte d'avant modification, transcription des vocaux.
- Assistant : photos, PDF et textes ; conversation à voix haute avec trois voix. Cinq minutes au plus, compte pour cinq questions sur trente par jour.
- L'assistant utilise un modèle récent, car l'ancien s'arrête le 14 janvier 2027.
- École, sécurité, console et tableau de bord redessinés. Ondulation d'eau au toucher.
- Vingt langues pour les menus principaux. Le reste est encore en français. Traductions à faire relire.
- Android et Windows proposent la nouvelle version à l'ouverture.
- À régler : adresse sécurisée de colombeapp.com, clé de signature Android fixe.

## Version 0.3.4 : direction redessinée

- Créer un établissement, créer un tarif et Console COLOMBE redessinés. Le prix s’écrit normalement, sans unités mineures.

## Version 0.3.5 : page Paiement

- M-Pesa, Airtel Money, Orange Money et carte Visa, comme dans la simulation. Marqués « Bientôt » : aucun débit possible sans compte marchand.
- Le numéro de version se lit en bas de la page Profil, aussi sur le web.
- Espaces par niveau : Maternelle, Primaire, Secondaire, Université et Outils de cours. Ce qui n'est pas ouvert porte « Bientôt ».
- Tableau blanc personnel, reçus des frais payés, groupes de classe dans « Groupes ».

## Version 0.3.6 : créer un groupe

- Bouton « Nouveau groupe » bien visible en haut de « Groupes » et du filtre « Groupes » de Messages.

## Version 0.3.7 : ajouter un appareil

- Profil → Appareils connectés → « Ajouter un appareil » : code à scanner, lien et étapes. Le code n'ouvre pas le compte : il faut se connecter.

## Version 0.3.8 : appels de groupe

- Appel audio et appel vidéo en haut de chaque groupe ; les membres sont dans les trois points.
- Dans un appel à 3 ou 4, les invités sont maintenant reliés entre eux, pas seulement à celui qui appelle.
- Page Appels et réunions : groupes en haut, appels privés en dessous.

## Version 0.3.9 : vie de l'école, Profil Pro, contact

- Félicitations et discipline, journée de l'enfant, fiche santé et personnes autorisées.
- Profil Pro des enseignants, visible seulement après vérification.
- Statuts vidéo (une minute, 20 Mo).
- « À propos » et « Nous contacter » dans l'application et sur le site.
- Boutons de connexion en couleur, profils et cartes plus arrondis.

## Version 0.4.0 : l'assistant à la voix

- « Au revoir » ferme la conversation. « Colombe » la rouvre, si on l'accepte (page de l'assistant, Android et web).
- Message audio à l'assistant : il l'écrit, puis il répond.
- Les réponses arrivent mot après mot, et un bouton les arrête.
- La conversation vocale commence dès l'ouverture et répond plus vite.

## Mise à jour 33 : retour à la version 0.1.0

- Le numéro de version reste 0.1.0 tant que David n'en demande pas un autre. Les numéros 0.2 à 0.4 plus haut étaient de simples mises à jour.
- Une mise à jour augmente seulement le compteur, visible en bas de Profil.

## Mise à jour 34

- L'assistant répond plus vite, à l'écrit et à l'oral.

## Mise à jour 35

- Connexion par Google, sur le web et Android. Le bouton s'allume quand Google est activé dans Supabase.

## Mise à jour 36 : vérification générale

- Site : demande de démonstration, donner un avis, gérer mon compte. Un retour de connexion arrive toujours dans l'application.
- Message clair quand trop de comptes sont créés par e-mail.

## Mise à jour 37 : messages privés et nouvel affichage

- Chacun reçoit un nom d'utilisateur, avec un bouton pour inviter un ami. Un inconnu envoie d'abord une demande.
- Toucher un membre d'un groupe ouvre une discussion privée.
- Liste des messages plus claire, filtre « Privés », conversation avec plus de place et un seul bouton micro ou envoyer.

## Mise à jour 38 : la liste Personnes

- Après l'inscription, chacun peut choisir sa ville et apparaître dans la liste, ceux de la même ville d'abord.
- Réservée aux 18 ans et plus, dans les deux sens. Une demande reste nécessaire avant d'écrire.

## Mise à jour 39 : nouveau design

- Police Figtree, la même que le site, avec de vraies graisses.
- Fond calme, surfaces sobres, une seule couleur d'action. Statuts en haut des messages.
- Conversation refaite : bulles, fond dessiné, barre d'écriture.

## Mise à jour 40 : liste des discussions repensée

- Statuts en haut avec un trait par statut, recherche qui interroge aussi COLOMBE IA, discussions archivées, coches de lecture dans la liste.
- Nom et colombe en haut, accès direct aux appels et à l'assistant.

## Mise à jour 41 : numéros de téléphone

- Ajouter son numéro et ceux de ses proches ; un contact inscrit apparaît tout seul.
- Numéro jamais montré, pas encore vérifié par SMS : la première discussion reste une demande.

## Mise à jour 42 : répertoire et suggestions

- Retrouver d'un coup ses contacts avec le répertoire (application Android, Chrome sur Android), après accord.
- « Vous connaissez peut-être » : classe, école, groupes, amis en commun.

## Mise à jour 43 : recherche par nom

- Chercher une personne par son nom ou prénom, depuis la barre de recherche. Réservé aux 18 ans et plus qui l'acceptent, dans les deux sens.

## Mise à jour 44 : COLOMBE IA explique l'application

- Guides en images et en vidéo, refaits à chaque publication, montrés par l'assistant et dans l'Aide.
- Huit voix : femmes, hommes, jeunes filles et une petite voix d'enfant imitée ; français de France.
- Onglet Appels : réunion, appel audio ou vidéo, partage d'écran, journal des appels et nombre d'appels manqués.
- Neuf thèmes futuristes, à choisir dans Profil.
- « Comprendre une matière » : une leçon en écrans, avec des dessins et une question.

## Mise à jour 45 : les fichiers dans l'appareil

- Photos, vocaux et documents rangés automatiquement dans un dossier COLOMBE du téléphone ou de l'ordinateur. Réglage dans Profil.
- Nouveau site.

## Mise à jour 46 : COLOMBE IA crée des images

- Une image à partir d'une description, 3 par jour et par personne, 200 par jour au total. Demande contrôlée avant création.

## Mise à jour 47 : le calendrier

- Mois avec cours, devoirs, événements et tâches privées, détails complets, retards et jours à venir, lisible sans réseau.
- Tâches privées : catégorie, répétition, rappel, à cocher. Chacun ne voit que les siennes.

## Mise à jour 48 : COLOMBE IA se souvient, regarde et enseigne

- Mémoire : discussions gardées et reprises plus tard, essentiel retenu ; effacer une discussion, tout oublier ou couper la mémoire.
- À voix haute, montrer son écran, un PDF page par page ou une photo. L'écran est regardé quand la personne parle.
- Partage d'écran réparé sur Windows (choix de l'écran ou d'une fenêtre) et sur Android (avis visible pendant le partage).
- Vingt-quatre matières et tout autre sujet, niveau professionnel, cours complets de 6 à 10 chapitres.

## Mise à jour 49 : chercher sur Internet, et un nouveau site

- COLOMBE IA cherche en ligne, à l'écrit et à voix haute : explication, puis vrais liens de cours et de vidéos, vérifiés par le serveur. 3 recherches par jour et par personne, 100 au total.
- Boutons « Plus sur Google » et « Plus sur YouTube », et liens depuis les leçons et les cours.
- Site refait : clair, lumineux, avec les vrais écrans du jour.

## Site : scènes d'avant, en blanc

- Toutes les scènes du premier site, sur fond blanc, avec des transitions liées au défilement (inertie, titres mot à mot, appareils qui s'assemblent). Mouvement coupé si l'appareil le demande.

## Site : couleurs, explications et légèreté

- Fond blanc, avec un mélange de couleurs propre à chaque scène.
- « COLOMBE, expliquée simplement » : huit sujets, trois étapes chacun, un vrai écran, et une lecture à voix haute quand l'appareil a une voix française. Six questions simples.
- Moins de travail pour le téléphone : plus d'effets coûteux au défilement, animations arrêtées hors de l'écran.

## Site : bleu futuriste par endroits (27 décembre 2026)

- Bleu futuriste : accueil, thèmes, COLOMBE IA, haut de la page « Pour les écoles » et pied de page (classe `.bf`).
- Rouge : l’essai de messagerie. Blanc entre les scènes fortes. Dégradé de plusieurs couleurs à la fin.
- Règles tirées de 20 sites professionnels : titre court, un bouton principal par scène, même espacement, pied de page en colonnes.

## Mise à jour 51 : les appels

- Réparé : la réponse à un appel n'arrivait pas à l'appelant (son « type » était remplacé à l'envoi) et l'offre reçue n'était pas lue. Aucun appel ne pouvait se relier. Vérifié par un vrai appel entre deux navigateurs (`tool/apercu/appel.mjs`).
- Nouvel écran, le même partout : photo avec des ondes, étapes « Envoyé, Ça sonne, Connecté », durée, panneau de boutons.
- Sons : recherche, sonnerie, appel reçu, fin. « Ça sonne » s'affiche seulement si l'autre appareil le confirme (`20261227_appel_sonne.sql`).
- Activer la vidéo ou partager l'écran pendant un appel audio, rappeler, « déjà en ligne », et l'écran d'appel reçu se ferme si l'appelant raccroche.
- Sans relais TURN, deux réseaux mobiles fermés peuvent encore refuser de se relier : l'écran le dit.

## Mise à jour 52 : icône, thèmes et écrans

- Nouvelle icône : la colombe avec deux ailes et un rameau, la même sur Android (couches et version unie), Windows, le web, les notifications, le site et dans l'application. Dessin dans `tool/icone`.
- Trois thèmes de plus : Blanc (fond clair, texte foncé), Bleu futuriste, Noir et blanc. Les contrastes sont vérifiés par un test.
- Chaque écran est reconnu : téléphone, tablette, ordinateur, grand écran. La taille s'adapte seule ; « Affichage » permet Petite, Juste, Grande, Très grande, et « Moins de mouvements ». Le réglage reste sur l'appareil.
- Tablette : colonne d'icônes, et liste avec discussion côte à côte dès 840 points.

## Mise à jour 53 : belle journée, horaires et température

- « Belle journée » montre tout le calendrier du jour (cours, devoirs, événements, tâches) et se relit à chaque ajout. Elle s'ouvre seule, se ferme jusqu'au lendemain, et se rouvre par « Ma journée ».
- La direction règle une fois le début, une ou deux récréations, la fin des cours et les congés, pour l'école ou pour une classe (« Horaires »). Élèves, parents et enseignants voient la journée en direct. Rappels : 15 minutes avant le début, récréation, 5 minutes avant la reprise, fin. Ils se coupent dans les notifications.
- Température : `colombe-meteo` garde une copie par ville pendant trois heures au moins et n'envoie jamais la position d'une personne. Données MET Norway, CC BY 4.0. Éteinte tant que `private.weather_switch.enabled` est faux : une personne doit d'abord accepter https://docs.api.met.no/doc/TermsOfService
- Base : `20261227_journee.sql`.

## Mise à jour 54 : tous les emojis, et un téléchargement fluide

- 3 583 emojis (liste officielle Unicode, noms français) : familles, récents, recherche, couleur de peau, touche effacer. Aucune image copiée : chaque appareil dessine les siens, et ceux qu'un vieux téléphone ne connaît pas sont cachés. Fabrication : `tool/emojis/creer.py`.
- Réagir à un message avec n'importe quel emoji (`20261227_emojis.sql`). Un à trois emojis seuls s'affichent en grand.
- Mise à jour : une application par processeur, bien plus légère que l'application complète (`tool/android/alleger.sh`), avec la même signature et le même numéro.
- Le téléchargement continue pendant qu'on écrit, montre la vitesse et le temps restant, se met en pause, et reprend au même endroit après une coupure ou une fermeture. L'empreinte est toujours vérifiée avant l'installation.

## Mise à jour 55 : toute l'application dans ta langue, photo de profil, appel vidéo

- Langues : 2 100 textes en anglais, swahili et lingala (`assets/langues`). `lib/ui.dart` donne un `Text` qui traduit seul ; les mots des personnes passent par `Text.user` et ne sont jamais traduits. Les seize autres langues traduisent encore seulement les menus, et l'application le dit. Le lingala doit être relu par une personne qui le parle bien.
- Pour trouver les textes à traduire : `python3 -I tool/langues/extraire.py`.
- Toucher une photo l'ouvre en grand, avec zoom, puis Message, Audio, Vidéo, Infos.
- Appel vidéo : image plein écran, petite image à glisser et à échanger, boutons qui s'effacent, état du réseau, image plus légère (seule si le réseau est faible), micro coupé de l'autre, écran toujours allumé, petite fenêtre quand on sort (Android 8 et plus), et un appel qui se relie tout seul quand le réseau change.

## Mise à jour 56 : les communautés

- Plusieurs groupes au même endroit, des annonces que tous reçoivent (seuls les responsables écrivent), des événements avec « Je viens, Peut-être, Non », ajoutés au calendrier et rappelés une heure avant.
- Arrivée par code à dix lettres, avec ou sans accord d'un responsable ; le code se change. Dix essais ratés par heure au plus.
- Rôles : propriétaire, responsable, membre. Une communauté n'est jamais laissée sans propriétaire.
- Protection : être dans la même communauté ne rend pas deux inconnus visibles l'un pour l'autre. Un élève entre seulement dans une communauté de son école et ne la dirige pas. La liste des personnes est réservée aux responsables.
- Limites : 1 000 personnes, 50 groupes, 10 communautés créées par personne. Base : `20261228_communautes.sql`.

## Mise à jour 57 : couleurs franches, fond des discussions, et l'IA du projet

- Couleurs : sept teintes nettes, dessin toujours blanc sur couleur pleine (`Nuit.plein`), sans gris ni transparence. Les portraits sans photo suivent la même règle.
- Fond des discussions : dix fonds ou une photo, avec ou sans petits dessins, pour toutes les discussions ou pour une seule. Le choix reste sur l'appareil.
- IA du projet (Console COLOMBE, direction avec double vérification) : elle retrouve les bons passages du code et des documents, puis répond en montrant les lignes. `tool/rag/indexer.py` découpe tous les fichiers de texte (une cinquantaine de langages reconnus, les autres par blocs) ; seuls les morceaux changés sont refaits. Le découpage suit des règles, ce n'est pas un analyseur complet de chaque langage.
- Recherche : vecteurs de 384 nombres (`gte-small`, index HNSW), calculés gratuitement sur la machine de GitHub pour le code et dans Supabase pour la question, mots sans accents (index GIN), puis un classement commun. Base : `20261228_projet_ia.sql`. Fonction : `colombe-projet`. Action : `ia-projet.yml`, sans mot de passe (carte d'identité OIDC de GitHub).
- Jamais envoyé : fichiers binaires, traductions, clés, `.env`, et tout fichier qui ressemble à un secret.

## Mise à jour 58 : mise à jour automatique et événements datés

- Android : en Wi-Fi, COLOMBE télécharge la mise à jour sans rien montrer, puis l'installe trois minutes après qu'on l'a quittée, jamais pendant un appel ou un partage d'écran. Il faut Android 12 ou plus, et avoir autorisé COLOMBE à installer une première fois. Sinon, la ligne « Installer » apparaît. Les données mobiles restent un choix (Profil, Mise à jour de COLOMBE). Windows garde son bouton.
- Android vérifie que la signature est la même : une très ancienne application signée autrement doit être retirée puis réinstallée une fois.
- « Belle journée » montre la date du jour et les événements des trente prochains jours, chacun avec sa date, son heure et l'attente.
- Le nom sous l'icône est COLOMBE, en majuscules.

## Mise à jour 59 : atelier photo et photo d'école

- Atelier photo avant chaque envoi, statut ou photo de profil, et dans les Outils : douze filtres avec leur force, « Améliorer », lumière, contraste, couleurs, chaleur, bords sombres, cadrage, rotation, miroir, zoom. Appui long : voir l'original. « Enregistrer dans la galerie » garde le résultat. Tout se fait sur l'appareil (`lib/services/photo_edit.dart`).
- Photo d'école : un élève admis l'ajoute en entrant dans son école ; il a sept jours, puis elle devient obligatoire. Un parent relié ou la direction peut l'ajouter à sa place. Elle est privée (`school-photos`) et ne remplace pas la photo de profil, qui est publique.
- Bulletin : nouveau document A4 avec la photo au format 3 × 4 cm, en gris contrasté pour la photocopie, les résultats en tableau et la place des signatures. La photo du jour de la publication reste sur le bulletin. Base : `20261228_photo_ecole.sql`. `colombe-purge-comptes` efface ces photos avec le compte.

## Mise à jour 60 : en direct, tuteur, GIF et tarif

- Tableau en direct sur le site (`#direct`) et dans l'application (Outils) : comptes, en ligne, élèves, étudiants, professeurs, parents, écoles, pays. De vrais totaux par `colombe_public_stats()`, recalculés au plus toutes les huit secondes ; aucun nom, aucune école. « Étudiant » : son école n'a que l'université.
- Temps réel dans l'application (`lib/services/live.dart`) : école, calendrier, groupes et statuts se relisent seuls ; chacun ne reçoit que les lignes qu'il a le droit de lire.
- Limite des comptes : 2 000 000, dans `private.app_settings`. L'offre de Supabase a ses propres limites, bien plus basses.
- COLOMBE IA : tuteur socratique, une étape à la fois, tableau partagé (lignes `| … |`, « ? » pour la case de l'élève), suivi des lacunes, ressources variées.
- GIF : 26 animations dessinées par l'application, sans données mobiles, et 205 emojis animés Noto (Google, CC BY 4.0) allégés dans `site/gif`. Fabrication : `tool/gif/monde.py`, branche `essai/gif`.
- Tarif : la direction paie avec M-Pesa, Airtel Money, Orange Money ou Visa par FlexPay (`colombe-paiement`). Secrets `FLEXPAY_MERCHANT` et `FLEXPAY_TOKEN` à créer ; sans eux, la page dit que le paiement n'est pas ouvert. Jamais essayé avec un vrai compte marchand.
- Base : `20261228_direct_paiement_gif.sql`.

## Mise à jour 61 : l'université

- École → « Cours et modules » : facultés, cours (classe, matière, crédits), modules, leçons (texte, lien, fichier privé, durée) et progression de chaque étudiant. Brouillon tant que le cours n'est pas publié. Un parent relié voit les cours et la progression de son enfant.
- Un devoir peut appartenir à un cours et avoir un nombre de remises limité, compté par la base (`count_attempt`).
- Canal du cours : il existe dès que le cours est publié. L'heure de lecture est écrite par le serveur ; « Vu par » respecte le réglage des accusés de lecture.
- Bibliothèque : un document est ouvert à l'école, à une faculté ou à une classe ; le nombre de lecteurs est compté.
- Permissions : ce que donne le rôle (`school_role_permissions`), puis les exceptions par personne, pour l'école, une faculté ou une classe (`school_member_permissions`). Un refus passe avant un accord. Un élève ne reçoit jamais un pouvoir du personnel. Tout passe par `private.school_can()`.
- Journal (`private.colombe_school_audit`) : ajout seulement ; modifier, effacer ou vider est refusé, même au propriétaire de la base. Chaque ligne porte l'empreinte de la précédente : si quelqu'un coupe la protection et change une ligne, la page Journal le montre.
- Toujours Supabase, pas NestJS, Redis ni BullMQ. Cours en direct filmés, enregistrement HLS et présence au direct : pas faits, ils demandent un service vidéo payant.
- Base : `20261228_universite.sql`.

## Mise à jour 62 : le cours en direct

- Dans un cours publié, onglet « Direct » : le professeur commence tout de suite ou programme ; la classe reçoit une notification et entre. Il parle, ouvre sa caméra, partage son écran, donne ou reprend le micro, fait sortir quelqu'un et termine.
- Un élève regarde et écoute. Sa caméra reste fermée ; il lève la main et ne parle que si le professeur lui donne le micro. Le droit est posé par LiveKit, pas par l'application.
- Présence : le serveur compte les minutes de chacun (`colombe_live_beat`, toutes les 25 secondes). Le professeur voit la liste après le cours.
- Un direct sans professeur pendant dix minutes, ou de plus de trois heures, se ferme seul. 90 élèves au plus : l'offre gratuite LiveKit s'arrête à 100 connexions et 5 000 minutes.
- `colombe-live` signe le billet d'entrée ; les réglages LiveKit sont dans le coffre Supabase (`LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`), lus seulement par le serveur.
- Pas encore : enregistrement (HLS). Il demande un espace de stockage et l'accord des familles pour les mineurs.
- Base : `20261228_cours_direct.sql`.

## Mise à jour 63 : une seule barre de recherche

- La liste « Personnes · ville » est retirée de l'accueil et de « Nouvelle discussion ». La barre de recherche trouve tout de suite, dès deux lettres : discussions, personnes, groupes et communautés.
- Chercher ne demande plus aucun réglage. Pour être trouvé par son nom, une seule question : « As-tu 18 ans ou plus ? ». Le réglage reste dans Mon compte. Un élève n'est visible que dans son école et ne cherche pas d'inconnus.
- Une communauté peut se montrer dans la recherche ; ses responsables le décident. On y entre avec les mêmes règles qu'avec le code.
- Base : `20261228_recherche_directe.sql`. `colombe_people_near` reste pour les anciennes versions.

## Mise à jour 64 : écrire directement

- Entre adultes qui ont dit oui (18 ans ou plus), on écrit tout de suite, sans demande. Avant la première réponse : cinq messages au plus, ni photo, ni vocal, ni appel, ni accès aux statuts ; l'autre accepte, bloque ou signale. Vingt nouvelles personnes par jour au plus.
- Les moins de 18 ans, les élèves et ceux qui n'ont rien dit gardent la demande à accepter.
- L'adresse e-mail entière trouve la personne. L'adresse n'est jamais renvoyée ; vingt essais par jour.
- L'âge est demandé une seule fois, à l'inscription. Avec Google, la question vient à la première ouverture.
- Base : `20261228_ecrire_directement.sql`.

## Mise à jour 65 : les cotes, l'appel et le bulletin complet

- Une cote n'existe qu'à un endroit (`school_marks`). La base calcule le total, le pourcentage et la place ; le bulletin publié garde une copie datée, que le parent signe.
- L'appel se fait pour toute la classe. Une période clôturée ne change plus.
- Base : `20261229_cotation_bulletin_appel.sql`.

## Mise à jour 66 : le registre et l'identité de l'école

- Un élève s'inscrit sans compte ni téléphone ; un code lui donne sa fiche plus tard, un autre relie ses parents.
- Rôles du personnel : direction, préfet, enseignant, secrétaire, caissier, surveillant. Un départ ferme les accès sans effacer l'histoire.
- Base : `20261229_membres_et_identite.sql`.

## Mise à jour 67 : tout est relié

- Fil et agenda de l'école, copies en photo, groupe de classe avec noms et vocaux, contacts pour les parents, présence au direct, discipline et crédits au bulletin.
- Base : `20261229_tout_relie.sql`.

## Mise à jour 68 : emploi du temps, fin d'année et quiz

- Emploi du temps par semaine (`school_timetable`) : la direction et le préfet le remplissent. Une classe, un professeur ou une salle ne peut pas être prise deux fois à la même heure. Il suit les affectations et entre dans la journée du calendrier.
- Fin d'année (`school_decisions`) : le pourcentage additionne les bulletins publiés. La direction ou le préfet décide, la direction publie, puis fait passer la classe. L'élève garde ses anciennes classes.
- Nouvelle année : copie les classes, les périodes, les maxima, les professeurs, les cours, les leçons et l'emploi du temps. Ni les élèves ni les notes : ils passent avec les décisions.
- Quiz : un devoir avec `quiz = true`. Les questions et les réponses sont dans le schéma `private` ; l'élève reçoit la correction après son dernier essai ou la date limite. La note va seule dans les cotes, la meilleure copie compte, et une bonne réponse corrigée fait recompter toutes les copies.
- Base : `20261229_horaire_annee_quiz.sql`.

## Mise à jour 69 : finances, documents, statistiques et grandes écoles

- Un frais appartient à une année (`school_fees.year_id`) : un ancien élève ne reçoit pas les frais de l'année suivante. `private.fee_owed()` est le seul calcul de ce que chacun doit.
- Réductions (`school_fee_discounts`) : la direction seule les accorde. Caisse (`school_cash`) : entrées, dépenses et salaires s'ajoutent ou s'annulent, jamais réécrits. Les salaires ne se voient que par la direction et la personne ; la caisse voit le montant sans le nom, pour que son solde reste juste.
- Retards : rappel à la famille, une fois tous les trois jours au plus.
- L'argent ne passe pas par l'application. Le paiement en ligne des frais attend le compte marchand FlexPay.
- Documents : cartes d'élève (le code ne porte que le matricule), attestations, listes, palmarès, Excel. Le cachet ne sort que pour la direction.
- Statistiques (`colombe_school_stats`) : comptées par la base, pour la direction et le préfet.
- Grandes écoles : tables lues par morceaux de 1 000 lignes (`everyRow`), fiche d'élève et paiements lus à l'ouverture, listes avec recherche.
- Base : `20261230_finances_statistiques.sql`.

## Mise à jour 70 : université, forums, leçons audio et direct complet

- Inscription à un cours d'une autre promotion (`school_course_students`) : le professeur ouvre le cours, fixe les places et accepte. L'étudiant accepté voit les leçons, les devoirs, le canal et le direct de ce cours seulement.
- Crédits (`school_course_results`) : un cours est validé à 10 sur 20, la moyenne tient compte des crédits. Le relevé avec cachet ne sort que pour la direction.
- Mémoire (`private.school_theses`) : sujet, directeur, chapitres, dépôt, défense. Lu par l'étudiant, son directeur, la direction et le préfet.
- Forums : une question, des réponses, la bonne réponse marquée. Une réponse retirée est cachée, pas effacée.
- Leçons audio : enregistrées dans l'application ou jointes ; elles s'écoutent sans Internet une fois gardées.
- Direct : salle d'attente, petits groupes (de 2 à 8 salles, micro ouvert, sans caméra), sous-titres et replay.
- Sous-titres : la voix du professeur s'écrit seule dans Chrome sur ordinateur (français, anglais, swahili) ; partout ailleurs il tape la phrase. La fonction `colombe-sous-titres` traduit une seule fois par langue pour toute la classe, 600 demandes par jour au plus, avec la clé OpenAI du projet.
- Replay : COLOMBE n'enregistre pas le direct. Le professeur ajoute un lien ou un fichier de 25 Mo au plus et confirme l'accord des personnes qu'on entend.
- Base : `20261230_universite_direct.sql`. Serveurs : `colombe-live`, `colombe-sous-titres`.

## Mise à jour 71 : l'école en quatre langues

- Les textes des mises à jour 65 à 70 sont traduits en anglais, swahili et lingala, avec les titres des notifications. Les PDF officiels (bulletin, attestation, relevé) restent en français.
- Le lingala et le swahili doivent être relus par une personne qui les parle chaque jour.

## Mise à jour 72 : COLOMBE IA connaît l'école

- `colombe-ai` : recherche unique, écriture directe entre adultes, codes de l'école, cartes de chaque rôle, cours, direct, finances, documents, université. Le guide « Être trouvé par les autres », qui décrivait un ancien écran, est retiré.
- L'assistant ne voit ni les notes ni les dossiers : seulement ce que la personne écrit, joint ou ajoute.
- Les guides en images se lisent en anglais, swahili et lingala.

## Site : l'école en détail (29 décembre 2026)

- Page « Pour les écoles » : onze domaines avec de vrais écrans (`tool/site/ecole.mjs`), sécurité des données et mise en place corrigée (l'équipe COLOMBE crée l'établissement).
- Quatorze écrans de plus dans « Découvrir », treize réponses de plus dans l'aide, confidentialité complétée. La version de l'application ne change pas.

## Mise à jour 73 : la colombe de l'IA vit

- `VoiceOrb` refait : `OrbLife` calcule le mouvement (testé sans écran), le dessin suit. Elle aspire les sons quand elle écoute, tourbillonne quand elle réfléchit, envoie des vagues quand elle parle, dort quand le micro est coupé, et suit le doigt.
- Avec « moins d'animations » ou l'économie de batterie, elle bouge lentement au lieu de s'arrêter.
- Le volume est lu deux fois plus souvent. La même colombe est sur l'accueil de COLOMBE IA et sur le site.

## Mise à jour 75 : sauvegardes et alerte de panne

- Chaque nuit, une copie chiffrée de la base, gardée quatorze jours. Voir `SAUVEGARDE_RESTAURATION.md`.
- Quand l'application plante, `CrashService` garde l'erreur puis l'envoie (cinq par ouverture, vingt par jour). La base retire les adresses, les numéros et les textes cités, réunit les erreurs semblables et prévient les administrateurs.
- Console : « Santé de COLOMBE » avec la dernière copie, la clé de secours et les pannes.
- Chaque nuit à 3 h 47, `colombe-purge-comptes` efface pour toujours les comptes supprimés depuis plus de 30 jours (accord de David, 29 décembre 2026). Base : `20261231_horloge_effacement_comptes.sql`.
- Base : `20261231_sauvegarde_pannes.sql`. Serveurs : `colombe-sauvegarde`, `colombe-purge-comptes`.

## Mise à jour 76 : la copie de mes données est complète

- `colombe_export_my_data` ajoute les cotes et bulletins publiés, les crédits, les paiements scolaires, l'agenda, les tâches, l'assistant, le répertoire et les communautés. Rien de ce que l'école n'a pas encore publié n'y est.
- `colombe-ai` annonce douze thèmes.
- Base : `20261231_copie_mes_donnees.sql`.

## Mise à jour 77 : sans Internet, documents vérifiables, atelier IA

- **Appel et cotes sans Internet** : `SchoolOffline` garde les listes et les cahiers du professeur, puis envoie au retour du réseau. Le travail d'un collègue n'est jamais écrasé sans demander. L'espace École doit avoir été ouvert une fois avec Internet.
- **Contrôle des documents** : chaque bulletin et chaque reçu a un code. La page `#verifier` du site montre ce que l'école a enregistré, avec un nom raccourci (`colombe-verifier`).
- **Numéro national** de l'élève, sur sa fiche, l'attestation, la liste Excel et le bulletin.
- **Atelier IA** (`colombe-atelier`) : quiz et fiche de leçon pour l'enseignant, cartes de révision, traduction d'un message. Une demande compte dans les 30 du jour ; les traductions ont leur propre limite de 60.
- **Messages programmés** : envoyés par la base chaque minute, avec les mêmes règles qu'un envoi normal.
- Base : `20261231_controle_et_messages.sql`.

## Mise à jour 78 : messages qui disparaissent, stickers, position, empreinte

- **Messages qui disparaissent** : 24 heures, 7, 30 ou 90 jours, par discussion. La base fixe la date à l'envoi ; à l'heure dite, le message ne se lit plus, puis `colombe-disparus` efface ses fichiers et son texte. Une discussion signalée attend la direction, trente jours au plus. Les documents partagés restent. Une sauvegarde peut garder le texte environ deux semaines de plus.
- **Stickers** : seize dessins de COLOMBE, sans bulle autour, sans données mobiles.
- **Position** : envoyée une seule fois, après confirmation, jamais à une personne inconnue. Android et navigateur.
- **Empreinte** : ouvre le verrou sur Android 11 et plus. Le code marche toujours ; après cinq mauvais codes, l'empreinte ne suffit plus.
- Base : `20261231_messages_disparus.sql`.

## Mise à jour 79 : la voix sort par les enceintes

- L'IA vocale et les appels sur haut-parleur demandent les enceintes par la voie officielle d'Android 12 et plus, vérifient la réponse et recommencent à chaque prise de parole de l'IA.
- Au début d'une conversation avec l'IA, un volume d'appel trop bas monte à 85 %, puis revient comme avant à la fin. Un casque à fil garde le son.
- Dans Chrome sur Android, le micro des enceintes est choisi s'il existe.
- Sons d'appel refaits comme au téléphone (`tool/sons/telephone.py`) : cloche pour un appel reçu, tonalité pendant que ça sonne, bips à la fin. Sur Android, un appel reçu garde la sonnerie du téléphone.

## Mise à jour 80 : l'IA ne se répond plus, les appels dans la discussion

- Sur les enceintes d'un téléphone Android, le micro attend que COLOMBE ait fini de parler : elle ne s'entend plus. Toucher la colombe la coupe. Avec un casque à fil, on peut la couper à la voix.
- Elle laisse finir la phrase avant de répondre (`semantic_vad` moyen) et filtre les bruits lointains.
- Appels passés, reçus, refusés et manqués affichés entre les messages de la discussion, à leur heure. Toucher pour rappeler.

## Mise à jour 81 : la place et les limites

- Console → Santé de COLOMBE : personnes en ligne en même temps, actives ce mois, place des données et des fichiers, face à l'offre de Supabase. Alerte aux responsables à 70 % et à 90 %.
- Base : `20261231_place_et_limites.sql`, contrôle toutes les 5 minutes. Les limites sont dans `private.capacity`, à changer avec l'offre.

## Mise à jour 82 : un vrai écran d'appel, même téléphone verrouillé

- Android : `packages/colombe_appel` ouvre un écran avec le nom, « Refuser » et « Répondre » par-dessus l'écran verrouillé (`USE_FULL_SCREEN_INTENT`), et le style d'appel d'Android 12 et plus dans la notification. C'est une extension Flutter en Java pour exister aussi quand Firebase réveille COLOMBE fermée.
- « Refuser » prévient l'appelant sans ouvrir COLOMBE. « Répondre » déverrouille d'abord le téléphone, puis entre directement dans l'appel.
- Android 14 et plus : si l'affichage plein écran est coupé, COLOMBE le demande une fois.
- Base : `20261231_ecran_appel.sql` (`colombe_device_refuse`, par le jeton de l'appareil).
