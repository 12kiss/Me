# COLOMBE 0.2.0

## Ajouté

- Mon compte : nom, nom d’utilisateur, e-mail, mot de passe, pays, appareils connectés, personnes bloquées, confidentialité, copie des données, pause et suppression.
- Suppression : identité vérifiée, 30 jours pour annuler, puis effacement par `colombe-purge-comptes`.
- Messages : répondre, copier, réagir, modifier pendant 15 minutes, supprimer pour tous pendant 48 heures.
- Discussions privées : « Lu », « en ligne », « vu à », « écrit… ». Une seule discussion par paire de personnes.
- Groupes : création, responsables, ajout, retrait, départ. On ajoute seulement des personnes avec qui l’on parle déjà.
- Console : connectés, pays et activité des enseignants, mis à jour chaque minute.
- COLOMBE IA : règle des devoirs, suite de la conversation, protection des mineurs.

## Ordre de mise en service

1. Appliquer `backend/migrations/20261224_compte_messages_groupes.sql`.
2. Déployer `colombe-ai`, puis `colombe-purge-comptes` avec `verify_jwt = false`.
3. Créer le secret `COLOMBE_CRON_SECRET` (32 caractères ou plus) et une tâche quotidienne qui appelle `colombe-purge-comptes` avec l’en-tête `x-colombe-cron`.
4. Installer l’application 0.2.0. La version 0.1.10 continue de fonctionner avec la base mise à jour.

## À savoir

- Un compte effacé garde une ligne technique sans nom ni adresse, pour les bulletins et les anciens messages. Elle compte dans la limite des 1 000 comptes.
- L’école garde le nom de l’élève dans `school_memberships.registry_name`.
- Le dernier administrateur d’une école doit nommer un remplaçant avant de supprimer son compte.
- Les messages ne sont pas chiffrés de bout en bout.

## Reste à faire

Messages vocaux et photos dans la discussion, statuts de 24 heures, rôle parent, protection renforcée des mineurs, notifications, connexion par numéro, paiements réels, traductions complètes.
