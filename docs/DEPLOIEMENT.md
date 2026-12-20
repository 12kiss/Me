# Déploiement COLOMBE

## Préparation

Utiliser Flutter 3.50.3, Node.js 22 et Python 3. Sur Windows, installer Visual Studio avec la charge de travail « Développement Desktop en C++ ». Pour Android, installer Android SDK et accepter les licences avec `flutter doctor --android-licenses`.

```powershell
flutter doctor
flutter pub get
flutter analyze
flutter test
npm ci --prefix tool/sql_validation
npm test --prefix tool/sql_validation
```

## Environnement de test

Obtenir l’autorisation du propriétaire avant de créer un environnement ou d’engager des frais. Utiliser un projet Supabase de test autorisé et vérifier sa référence. Le projet existant de production est la valeur par défaut dans `lib/config/supabase_config.dart`. Pour les tests, fournir l’URL et la clé publiable avec `--dart-define=SUPABASE_URL=...` et `--dart-define=SUPABASE_PUBLISHABLE_KEY=...`. Ne jamais mettre une clé service_role dans Flutter.

Après sauvegarde et vérification de la restauration, appliquer les migrations sur la base de test uniquement, dans cet ordre, après les migrations historiques du dépôt.

1. `backend/migrations/20261220_school_platform.sql`
2. `backend/migrations/20261220_profile_photo_fix.sql`
3. `backend/migrations/20261220_message_safety.sql`
4. `backend/migrations/20261220_school_files.sql`
5. `backend/migrations/20261220_platform_console.sql`

Avec une connexion PostgreSQL de test autorisée, utiliser `psql "$env:TEST_DATABASE_URL" -v ON_ERROR_STOP=1 -f <fichier>` pour chaque fichier. Vérifier la cible avant chaque exécution. Conserver un journal des migrations appliquées. Ne pas rejouer une migration déjà appliquée.

## Applications

```powershell
flutter build apk --release
flutter build windows --release
flutter build web --base-href /Me/app/ --no-wasm-dry-run
```

Construire Windows sur Windows. Distribuer tout le dossier `build/windows/x64/runner/Release`. Pour Android, configurer les quatre secrets GitHub de signature attendus par `tool/configure_android_signing.py`. Conserver la clé de signature et sa sauvegarde dans un coffre sécurisé. Vérifier la signature avant toute distribution. Pour un domaine à la racine, utiliser `/app/` comme base web et définir la variable GitHub `COLOMBE_WEB_BASE_HREF`.

Le workflow de publication se déclenche sur main ou manuellement. Vérifier les tests, les secrets, la configuration Pages et obtenir l’accord du propriétaire avant de fusionner ou de publier.

## Paiement de test

Choisir un prestataire autorisé et adapter son API au contrat décrit dans `docs/ETAT_LIVRAISON.md`. Déployer les fonctions uniquement dans l’environnement approuvé. Configurer les secrets côté serveur. Le webhook doit vérifier la signature HMAC et son horodatage. Aucun paiement réel ne doit être activé avec ce code de test.
