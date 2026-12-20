# Guide des administrateurs

Un opérateur de confiance crée le premier superadministrateur dans la table privée `private.colombe_platform_admins`, avec l’identifiant UUID d’un utilisateur déjà vérifié. Cette opération doit être exécutée par un propriétaire de base autorisé, après validation de l’environnement.

Dans l’espace Établissements, le superadministrateur crée un établissement et désigne son administrateur initial. Il peut configurer les plans et les abonnements. Les tarifs sont saisis par le propriétaire.

Les actions administratives exigent une session avec double authentification. Ouvrir « Sécurité administrateur », enregistrer la clé TOTP dans une application d’authentification et saisir son code. Conserver les moyens de récupération dans un coffre sécurisé. En cas de perte du facteur, faire intervenir un opérateur Supabase autorisé.

L’administrateur d’établissement configure l’année, les périodes, les classes et les matières. Il examine les demandes d’adhésion, attribue les rôles autorisés, inscrit les élèves et affecte les enseignants aux classes et matières. Un compte peut appartenir à plusieurs établissements.

Les enseignants publient leurs contenus et corrigent les remises dans les classes affectées. Vérifier les bulletins avant publication. Les actions sensibles enregistrées par les procédures serveur sont disponibles dans le journal d’audit pour les opérateurs autorisés.
