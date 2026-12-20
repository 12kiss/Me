# Sauvegarde et restauration

Avant toute migration, obtenir l’accord du propriétaire et identifier explicitement la base ciblée. Sauvegarder la base avec un outil PostgreSQL compatible avec sa version.

```powershell
pg_dump --format=custom --file=colombe-backup.dump "$env:BACKUP_DATABASE_URL"
pg_restore --list colombe-backup.dump
```

Protéger la sauvegarde et limiter son accès. Une sauvegarde PostgreSQL ne contient pas les fichiers binaires de Storage. Sauvegarder séparément les objets et leurs métadonnées avec un accès autorisé. Conserver aussi les paramètres Auth et les secrets dans un coffre distinct.

Tester la restauration sur une base isolée et vide autorisée avec `pg_restore --exit-on-error --dbname "$env:RESTORE_TEST_DATABASE_URL" colombe-backup.dump`. Vérifier les comptes, affiliations, permissions, objets et parcours avant toute décision de mise en production. Ne jamais restaurer sur la production sans procédure approuvée.
