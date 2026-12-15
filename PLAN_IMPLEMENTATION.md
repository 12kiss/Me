# COLOMBE — plan de réalisation

Ce plan transforme l’affiche produit en lots livrables. Il distingue le code présent dans l’archive des services réellement actifs dans le projet Supabase consulté le 5 décembre 2026.

## État du projet et du backend

- Application Flutter Android avec connexion, profils, conversations privées et groupe, messages texte en temps réel.
- Les statuts « Nouveau » utilisent un curseur synchronisé par utilisateur et conversation; ils ne constituent pas une confirmation de lecture visible par les autres membres.
- Le schéma public comprend les tables de conversation, de lecture, de pièces jointes, de ressources/exercices pédagogiques, d’agenda et de quota IA; les tables applicatives ont RLS activé.
- Le serveur limite maintenant les comptes à 1 000 via le trigger `colombe_limit_five_users` et la fonction `private.enforce_colombe_user_limit()`.
- Le bucket privé `colombe-files` et ses politiques sont déployés; les pièces jointes sont limitées aux membres de la conversation.
- L’audit Supabase ne relève actuellement que la protection Auth contre les mots de passe compromis désactivée.
- La copie contient les plateformes Android et Windows Flutter. Les builds natifs Android/Windows restent à valider sur leurs toolchains respectifs.
- La clé intégrée dans le client est une clé publishable. Aucune clé secrète serveur ne doit être ajoutée au client.

## Lots de développement

### 0. Socle et sécurité — migration appliquée, suivi restant

- Vérifier et documenter les règles RLS, les fonctions `SECURITY DEFINER`, la création des comptes et le fonctionnement des abonnements Realtime.
- Activer la protection des mots de passe compromis après validation des paramètres Auth.
- La limite de compte a été portée de 20 à 1 000; les triggers de création de profil et d’adhésion au groupe sont conservés.
- Définir les rôles administrateur, enseignant et membre, avec contrôle côté serveur.
- Mettre en place les métriques, sauvegardes et tests de charge avant d’ouvrir les inscriptions.

### 1. Messagerie, appels individuels et documents — intégrés, essais réseau requis

- Conserver les conversations privées et de groupe existantes.
- Le partage de pièces jointes est relié à un bucket privé et à des politiques fondées sur l’appartenance à la conversation.
- Les métadonnées des pièces jointes et les limites de téléversement sont déployées.
- Le curseur de lecture est synchronisé par utilisateur et conversation.
- Les appels vidéo individuels utilisent WebRTC; les invitations et la signalisation passent par des canaux Supabase Realtime privés autorisés selon l’appartenance à la conversation.
- Le partage d’écran remplace la piste vidéo de l’appel sur Android/Windows.
- Une fonction Edge protégée par JWT peut délivrer des identifiants TURN temporaires signés par utilisateur.

**Critère de sortie :** seuls les membres peuvent lire les pièces jointes; les signaux d’appel de groupe sont limités aux participants invités qui ont accepté.

### 2. Cours et agenda — publication, réponses, agenda personnel

- Les modèles et écrans de consultation des ressources et exercices publiés sont en place; chaque membre peut gérer son agenda personnel.
- Les rôles `teacher` et `admin` permettent de publier des cours PDF, exercices et événements partagés depuis l’application.
- Les membres peuvent déposer ou modifier leurs réponses; RLS réserve la lecture des réponses à l’auteur et aux enseignants/administrateurs.
- Concevoir la recherche, le tri et les états vide/chargement/erreur.

**Critère de sortie :** un administrateur ou enseignant publie un cours et un événement; un membre autorisé les consulte depuis Android et Windows.

### 3. Mode hors connexion — copies locales des documents

- Les cours et fichiers peuvent être stockés dans le dossier privé de l’application et rouverts hors connexion.
- Les 250 derniers messages de chaque conversation ouverte sont mis en cache localement par utilisateur afin de rester consultables hors connexion; le cache n’est pas chiffré.
- Les envois hors ligne sont stockés dans une file locale par compte et conversation; la RPC `send_message_idempotent` évite les doublons lors des reprises réseau.
- Les reprises sont tentées toutes les 25 secondes dans la conversation ouverte, puis au prochain affichage; la synchronisation en arrière-plan, l’expiration et le chiffrement local restent à définir.
- Limiter explicitement les données conservées localement et protéger les contenus privés.

**Critère de sortie :** les contenus déjà téléchargés restent consultables hors ligne; les messages en attente se synchronisent sans doublons dans une conversation réouverte. La synchronisation quand l’application est fermée n’est pas prise en charge.

### 4. Appels et partage d’écran — appels individuels et petits groupes implémentés

- WebRTC (`flutter_webrtc`) est utilisé sur Android/Windows; Supabase Realtime Broadcast privé assure invitation et signalisation.
- Les réunions de groupe relient l’hôte à trois invités maximum (quatre participants au total); le contrôle d’accès serveur n’autorise que les invitations enregistrées et les membres ayant accepté.
- Les appels de groupe utilisent un maillage direct sans SFU: l’hôte envoie une piste à chaque invité, ce qui limite l’échelle et augmente son débit montant avec chaque participant.
- Les permissions caméra/micro sont ajoutées au manifeste Android généré par le workflow; la page propose coupure micro/caméra, refus d’invitation et fin d’appel.
- Le partage d’écran remplace la piste vidéo de l’appel.
- Provisionner/configurer un relais TURN et renseigner les secrets Edge `TURN_URLS` / `TURN_SHARED_SECRET`; les invitations push, reconnexion réseau et tests multi-appareils restent à faire.

**Critère de sortie à vérifier sur appareils :** jusqu’à quatre membres peuvent rejoindre une réunion, couper leur micro/caméra, partager l’écran et quitter; la couverture réseau reste à valider.

### 5. COLOMBE IA

- Définir les cas d’usage autorisés (aide aux cours, résumé, recherche documentaire).
- Faire transiter les requêtes par un backend sécurisé; ne jamais embarquer une clé de fournisseur IA dans l’application.
- Définir consentement, conservation, coûts, quotas et restrictions sur les données personnelles.

**Critère de sortie :** les réponses sont accessibles uniquement aux utilisateurs autorisés, les quotas sont appliqués côté serveur et les données envoyées sont documentées.

### 6. Windows, qualité et déploiement

- Vérifier chaque dépendance native Windows, les fenêtres redimensionnables et la saisie clavier/souris; signer et packager la version de production.
- Adapter la navigation et les mises en page aux fenêtres redimensionnables et à la saisie clavier/souris.
- Configurer une signature Android de production et le packaging Windows.
- Piloter par étapes avant l’objectif de 1 000 utilisateurs en RDC.

## Réalisations dans cette copie

- Ajout d’un écran d’accueil pour les huit modules et de parcours vers la messagerie, les cours/exercices, l’agenda, les fichiers, l’assistant IA et les contenus hors connexion.
- Ajout du chargement des cours et exercices publiés, du CRUD d’agenda personnel, du partage privé de pièces jointes, du lecteur PDF et des copies hors connexion de fichiers.
- Ajout d’un statut de lecture local monotone et synchronisé, avec une fonction RPC `SECURITY INVOKER` qui empêche le curseur de reculer.
- Remplacement des écritures de statut dans `build` par une mise à jour lors des événements du flux de messages.
- Ajout du client d’assistant pédagogique et du code source de la fonction Edge avec validation JWT, limite de 30 requêtes/24 h, plafond de prompt à 4 000 caractères et journalisation de métadonnées sans prompts.
- Ajout des plateformes Android et Windows, ainsi que d’un workflow GitHub Actions qui prépare les builds APK Android et binaire Windows. `flutter analyze` passe sans problème sous Flutter 3.50.1 / Dart 3.14.0; le build Android local échoue pendant l’initialisation de Gradle 9.5.0 avec `The settings are not yet available for build`, donc aucun APK n’a été produit ici. Le build Windows n’a pas été tenté, car Visual Studio Desktop C++ n’est pas installé.
- Ajout des politiques RLS de signalisation pour les invitations ciblées par conversation et les salons d’appel privés, vérifiant l’appartenance au groupe.
- Ajout des rôles `member`, `teacher`, `admin`, d’une interface de publication pédagogique et des réponses d’exercices, accessibles aux seuls rôles autorisés.
- Ajout d’un appel vidéo individuel et du partage d’écran avec permissions Android et mise à niveau du minSdk du build à 23.
- Déploiement de `colombe-turn-credentials`; l’application l’utilise si les secrets du relais sont configurés et retombe sur STUN s’ils ne le sont pas.

## Dépendances encore nécessaires

- Quatorze migrations produit sont appliquées, dont `idempotent_message_delivery`, `group_call_invitations`, `group_call_sessions`, `group_call_write_privileges` et `group_call_expiry_cleanup`; RLS et les droits Realtime empêchent les membres non invités de lire la signalisation des réunions de groupe. L’avertissement Auth restant concerne la protection des mots de passe compromis.
- Ajouter `OPENAI_API_KEY` aux secrets Edge Supabase; la fonction IA est déployée avec JWT obligatoire, mais sans cette clé elle renvoie `assistant_not_configured`.
- Attribuer un rôle dans Supabase SQL Editor, par exemple `update public.profiles set app_role = 'admin' where id = '<UUID utilisateur>';`.
- Ajouter `TURN_URLS` et `TURN_SHARED_SECRET` après avoir provisionné coturn. Les réunions de groupe sont limitées à quatre personnes via un maillage WebRTC; un SFU et des notifications push restent à prévoir pour monter en charge et joindre les membres lorsque l’application est fermée.
- Le mode hors connexion couvre les fichiers téléchargés, le cache des 250 derniers messages et une file d’envoi différé idempotente. La file est rejouée dans la conversation ouverte ou réouverte; synchronisation en arrière-plan, expiration et chiffrement local restent à construire. Cache et file ne sont pas chiffrés.
- La résolution Pub et `flutter analyze` réussissent ici avec Flutter 3.50.1 / Dart 3.14.0. Le build APK local échoue encore pendant l’initialisation Gradle avec `The settings are not yet available for build`; relancer dans Android Studio/CI et corriger la configuration Gradle si l’erreur s’y reproduit. Aucun APK n’est inclus. Les plateformes Android et Windows sont dans la copie; Windows exige Visual Studio Desktop C++ et le mode développeur pour les symlinks `pdfrx` et n’a pas été compilé ici. Le plugin WebRTC requiert Android minSdk 23, réglé par `tool/configure_android_webrtc.py`.
- Des appareils/comptes de test et des tests de charge sont requis avant d’annoncer la capacité de 1 000 membres. Le plafond serveur n’est pas un test de capacité.
- Des appareils/comptes de test couvrant les rôles, plusieurs membres, plusieurs appareils et une connexion instable.
