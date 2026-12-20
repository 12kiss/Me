# État de livraison

La branche contient les migrations scolaires, les règles d’accès, les écrans d’adhésion et de gestion, les parcours pédagogiques, la messagerie scolaire, des protections de messagerie et une intégration de paiement de test. Le site peut distribuer les versions Android et Windows et héberger l’application web.

## Paiements

Les fonctions Edge attendent une passerelle HTTPS autorisée. Le serveur reçoit une demande de paiement avec l’identifiant interne, le montant, la devise et le mode sandbox. La passerelle renvoie une URL de paiement hébergée sur un domaine autorisé. Le webhook envoie le corps JSON signé par HMAC SHA-256 sur l’horodatage, un point et le corps brut. La confirmation est idempotente côté base.

Le prestataire, ses identifiants et la disponibilité d’Orange Money, Airtel Money, M-Pesa et des cartes restent à confirmer. Aucun opérateur réel n’est activé. Le quatrième opérateur demeure à définir. Les données complètes de carte ne doivent jamais transiter par COLOMBE.

## Validation restante

- Tester les migrations et les règles RLS sur un véritable projet Supabase de test, avec deux écoles et des comptes distincts.
- Valider la double authentification TOTP sur Supabase de test. Les actions administratives exigent le niveau de session aal2.
- Compléter la gestion des incidents et des comptes dans la console globale, les procédures de confidentialité et les exports/suppressions de comptes.
- Compléter les traductions des écrans et vérifier les formats locaux et l’accessibilité.
- Vérifier les parcours de fichiers scolaires, les notifications sur appareil, les paiements avec le prestataire et la restauration.
- Mesurer la charge, la latence, le stockage et les quotas pour l’objectif de 1 000 utilisateurs. Cette capacité reste à valider.
- Valider les versions signées sur appareils Android et Windows et le site sur navigateur avant publication.

Les fonctionnalités IA, appels, réunions, partage d’écran et espace parents restent soumises à validation de leur périmètre et des coûts. Aucune dépense ni migration de production n’est effectuée par cette livraison.
