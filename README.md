# COLOMBE 🕊️ — plateforme Flutter Android et Windows

L'application Flutter utilise le projet Supabase indépendant **COLOMBE** avec une clé publishable (clé publique conçue pour les applications clientes).

## Configuration Supabase

- Projet Supabase : `tcwztbxkuuogwjhtykyl`
- URL : `https://tcwztbxkuuogwjhtykyl.supabase.co`
- L'application utilise une clé publishable, prévue pour les clients mobiles.
- Les tables, fonctions, triggers et politiques RLS du projet lié ont été inspectés. Les avis de sécurité encore ouverts figurent dans `PLAN_IMPLEMENTATION.md`.
- `backend/schema.sql` est un mémo, pas le schéma déployé. Les migrations exécutées sont conservées dans `backend/migrations/`.

### Inscription et connexion

Les inscriptions par e-mail sont ouvertes dans Supabase Auth. Chaque personne choisit son mot de passe dans l’application (8 caractères minimum) et confirme son adresse e-mail avant sa première connexion. Les nouveaux comptes reçoivent automatiquement un profil membre et l’accès au groupe commun. Le serveur limite les comptes à 1 000.

## Créer jusqu'à 1 000 comptes membres

Depuis l’écran de connexion, choisir **Créer un compte**, saisir le nom, l’adresse e-mail et un mot de passe, puis confirmer l’adresse depuis l’e-mail reçu. Le trigger historique `colombe_limit_five_users` applique désormais une limite de 1 000 comptes, mise à jour dans [`20261205_product_modules.sql`](./backend/migrations/20261205_product_modules.sql). Les profils et l'adhésion au groupe commun sont créés par `on_colombe_user_created`.

Lien direct : https://supabase.com/dashboard/project/tcwztbxkuuogwjhtykyl/auth/users

Ne pas communiquer les mots de passe dans un groupe public. L'administrateur doit transmettre les identifiants aux membres par un canal sûr. Le déclencheur PostgreSQL bloque le 1 001e compte, y compris si sa création est tentée depuis le tableau de bord.

## Construire l'APK Android

Prérequis : Flutter stable (Dart 3.14 / Flutter 3.50 ou plus récent), Android Studio et Android SDK (sur un ordinateur Windows/macOS/Linux).

Dans le dossier `COLOMBE` :

```bash
# À exécuter uniquement si le dossier android/ n’est pas présent :
# flutter create --platforms=android --org com.colombe .
python tool/configure_android_webrtc.py
flutter pub get
dart run flutter_launcher_icons
flutter analyze
flutter build apk --release
Copy-Item build\app\outputs\flutter-apk\app-release.apk build\app\outputs\flutter-apk\COLOMBE.apk
```

APK final : `build/app/outputs/flutter-apk/COLOMBE.apk`.

**Distribution production :** le projet Android généré signe actuellement le build release avec la clé debug Flutter. Cette APK est installable pour validation, mais ne doit pas être publiée ni distribuée comme version de production. Configurer une clé de signature release conservée hors du dépôt avant diffusion; ne jamais mettre le keystore ou ses mots de passe dans le code.

## Construire l’application Windows

La plateforme Windows Flutter est incluse dans cette copie (`windows/`). Installer Visual Studio avec la charge de travail **Développement Desktop en C++**, activer le mode développeur Windows (requis par les liens symboliques de `pdfrx`), puis lancer dans le dossier `COLOMBE` :

```powershell
flutter pub get
flutter analyze
flutter build windows --release
```

Le répertoire final se trouve dans `build/windows/x64/runner/Release/`.

### Construction automatique sur GitHub

Le workflow `.github/workflows/android-apk.yml` génère les projets Android et Windows, analyse le code et publie les deux builds comme artefacts. Après avoir placé ce dossier dans un dépôt GitHub, lancer **Actions → Build COLOMBE Android and Windows → Run workflow**, puis télécharger `COLOMBE-Android-APK` ou `COLOMBE-Windows-Release`.

Vérification locale du 5 décembre 2026 : `flutter analyze` passe sans aucun problème sous Flutter 3.50.1 / Dart 3.14.0. L’APK n’a pas pu être générée dans cet environnement : Gradle 9.5.0 échoue pendant l’initialisation avec `The settings are not yet available for build`. Aucun APK n’est inclus dans cette archive; relancer le build dans Android Studio ou GitHub Actions. Le build Windows n’a pas été exécuté ici : Visual Studio C++ manque dans l’environnement; activer aussi le mode développeur Windows pour les liens symboliques `pdfrx`.

## Fonctionnalités de cette première version

- Connexion e-mail / mot de passe.
- Liste des discussions privées et accès au groupe commun.
- Création d'une discussion privée entre deux membres.
- Messages texte en temps réel.
- Icône de lancement 🕊️.
- Limite serveur de 1 000 comptes.

## Modules COLOMBE en cours d’intégration

La copie de travail inclut les conversations privées, les appels vidéo individuels, le partage d’écran, une bibliothèque de cours PDF, les exercices avec dépôt de réponses, la gestion pédagogique, l’agenda personnel, les pièces jointes privées et la consultation hors connexion de fichiers et des 250 derniers messages par conversation. Une file locale conserve aussi les messages non envoyés; leur livraison est idempotente côté serveur pour éviter les doublons. Le schéma est appliqué au projet COLOMBE et suivi dans `backend/migrations/`.

Un rôle enseignant/administrateur peut publier les cours, exercices et événements partagés depuis l’application. L’administrateur affecte le rôle depuis le SQL Editor Supabase; les membres peuvent créer et modifier leur agenda personnel. Les fichiers restent dans un bucket privé et les réponses d’exercice ne sont visibles que par leur auteur et les enseignants/administrateurs.

Pour désigner le premier administrateur : dans le SQL Editor Supabase, remplacer `<UUID utilisateur>` par l’identifiant de l’utilisateur à promouvoir, puis exécuter `update public.profiles set app_role = 'admin' where id = '<UUID utilisateur>';`. Les rôles disponibles sont `member`, `teacher` et `admin`; les comptes ordinaires ne peuvent pas modifier leur propre rôle.

Ces dépendances demandent Dart 3.14 / Flutter 3.50 ou plus récent. Les plateformes Android et Windows sont incluses. Sur Windows, `pdfrx` demande l’activation du mode développeur Windows pour construire ses liens symboliques.

Les appels individuels et les réunions de groupe jusqu’à quatre participants (hôte compris) utilisent WebRTC et Supabase Realtime. La réunion de groupe crée une connexion directe entre l’hôte et chaque invité; elle n’utilise pas de serveur SFU. La signalisation de groupe n’est accessible qu’aux participants invités qui ont rejoint. Les notifications d’appel quand l’application est fermée, un relais TURN opérationnel et les essais réseau multi-appareils restent nécessaires pour la production. COLOMBE IA dispose d’un écran et d’une fonction Edge sécurisée, mais attend une clé OpenAI dans les secrets Supabase.

### Activer COLOMBE IA

La fonction Edge `colombe-ai` est déjà déployée avec JWT obligatoire. Ajouter `OPENAI_API_KEY` dans **Supabase → Edge Functions → Secrets** pour activer les réponses. `OPENAI_MODEL` peut remplacer le modèle par défaut `gpt-4o-mini`. La fonction limite les prompts à 4 000 caractères et les comptes à 30 demandes par période glissante de 24 heures; elle ne conserve que l’identifiant du compte, la taille du prompt et l’heure. Le prompt et la réponse ne sont pas écrits dans la base. Pour un nouveau projet, déployer `backend/functions/colombe-ai/index.ts` avant de configurer la clé.

### Configurer le relais WebRTC TURN

La fonction Edge `colombe-turn-credentials` est déployée avec JWT obligatoire. Pour assurer les appels derrière les réseaux NAT/firewall, provisionner un serveur TURN compatible coturn, puis définir `TURN_URLS` (une ou plusieurs URL `turn:`/`turns:` séparées par des virgules), `TURN_SHARED_SECRET` (secret partagé avec coturn) et éventuellement `TURN_CREDENTIAL_TTL_SECONDS` (300 à 3 600 secondes) dans les secrets Edge Supabase. La fonction délivre ensuite des identifiants temporaires liés au compte. Sans ces secrets, l’application essaie uniquement STUN et certains réseaux ne pourront pas établir d’appel. Ne jamais mettre le secret TURN dans l’application cliente.

Le build Android ajoute les autorisations caméra/micro, fixe le `minSdk` à 23 et ajoute les règles ProGuard du plugin WebRTC. Python 3 doit être installé pour exécuter `tool/configure_android_webrtc.py` lors d’un build local.

Le cache et la file d’attente sont stockés dans les préférences locales par compte et conversation; ils ne sont pas chiffrés. Les messages en attente sont réessayés toutes les 25 secondes tant que la conversation reste ouverte, puis au prochain affichage de cette conversation. La synchronisation en arrière-plan et les règles d’expiration restent à faire. Les notifications push, notes vocales et le chiffrement de bout en bout ne sont pas inclus. Le statut de lecture est synchronisé par utilisateur et conversation, sans afficher de confirmation de lecture aux autres membres.

## Sécurité

La clé publishable intégrée dans l'application est publique par conception; aucune clé `service_role` / `sb_secret` n'est présente dans les sources. Les pièces jointes utilisent un bucket privé et des règles RLS inspectées. Le chiffrement TLS protège le transport, mais cette version ne fournit pas encore de chiffrement de bout en bout.

## Site de téléchargement

Le site public COLOMBE est publié sur GitHub Pages à l’adresse https://12kiss.github.io/Me/. Le workflow GitHub Actions compile les versions Android et Windows, actualise les téléchargements du site, puis le redéploie.

Le ZIP Windows contient le dossier d’exécution complet ; après extraction, lancer colombe.exe. Le binaire n’est pas signé.

### Signature permanente Android (mises à jour directes)

Pour qu’un APK remplace une installation précédente, toutes les versions doivent conserver la même clé de signature. Dans **GitHub → Settings → Secrets and variables → Actions**, ajouter les secrets du keystore COLOMBE :

- `COLOMBE_ANDROID_KEYSTORE_BASE64` : contenu Base64 du fichier keystore
- `COLOMBE_ANDROID_STORE_PASSWORD` : mot de passe du keystore
- `COLOMBE_ANDROID_KEY_ALIAS` : alias de la clé
- `COLOMBE_ANDROID_KEY_PASSWORD` : mot de passe de la clé

Le workflow configure automatiquement la signature quand ces quatre secrets sont présents. Si aucun n’est configuré, le workflow conserve la configuration Flutter par défaut; ces APK ne peuvent pas garantir une mise à jour par-dessus une installation signée autrement.
