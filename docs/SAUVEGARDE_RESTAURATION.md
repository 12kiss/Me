# Sauvegarde et restauration

## Ce qui se fait seul

- Chaque nuit à 3 h 17 (Bunia), `pg_cron` appelle `colombe-sauvegarde`. Toutes les tables de `public` et `private`, et les comptes (`auth.users`, `auth.identities`, `auth.mfa_factors`), sont serrés et chiffrés (AES-256-GCM), puis rangés dans l'espace privé `sauvegardes`, un dossier par jour. `plan.bin` arrive en dernier : sans lui, la copie n'est pas finie.
- Une copie est gardée quatorze jours.
- À 6 h 07, `private.watch_backups()` prévient les administrateurs si la dernière copie a plus de 30 heures.
- La console COLOMBE montre la dernière copie, dans « Santé de COLOMBE ».

## Ce qui n'est pas copié

- Le coffre (Vault) et les secrets des fonctions : LiveKit, OpenAI, Firebase. Ils se remettent à la main.
- L'index du code pour l'IA du projet : il se refait seul.
- Les fichiers des personnes (photos, documents, vocaux), tant que le dépôt privé n'existe pas.

## La clé de secours

Elle est née dans le coffre de la base. L'administrateur la voit dans la console, avec sa double vérification, et chaque lecture est notée au journal. Elle doit être écrite sur papier : si le projet Supabase disparaît, elle disparaît avec lui.

## La copie hors de Supabase

1. Créer le dépôt **privé** `12kiss/COLOMBE-sauvegardes`, branche `main`.
2. Y mettre `tool/sauvegarde/depot-prive.yml` sous le nom `.github/workflows/sauvegarde.yml`.

Le dépôt n'a besoin d'aucun mot de passe : GitHub signe sa carte d'identité, que `colombe-sauvegarde` vérifie. Si le dépôt devient public, la porte se ferme. GitHub garde seulement des fichiers chiffrés, pendant 30 jours. Le dimanche, les fichiers des personnes partent aussi.

## Remettre une sauvegarde

1. Télécharger le dossier du jour.
2. `node tool/sauvegarde/restaurer.mjs <dossier>` demande la clé, vérifie la copie et compte les lignes. Rien n'est écrit.
3. Préparer une base **vide** : un nouveau projet Supabase, avec les migrations de `backend/migrations` appliquées.
4. `npm i pg`, puis `node tool/sauvegarde/restaurer.mjs <dossier> "<adresse de la base>"`. Il faut écrire OUI.
5. Vérifier les comptes, les écoles et les droits avant d'ouvrir aux personnes.

Ne jamais remettre une sauvegarde sur la base en service sans l'accord de David. La remise est essayée à chaque validation SQL (`validate_compte.mjs`) sur une base d'essai : les tables sont vidées, puis retrouvées à l'identique. Elle n'a pas encore été essayée sur un vrai second projet Supabase.
