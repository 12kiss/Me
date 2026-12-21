# Messagerie COLOMBE 0.1.7

Les discussions affichent des avatars circulaires et des bulles arrondies.
Dans Profil, choisir un des douze avatars ou importer une photo.
Une discussion privée propose un bouton d’appel vidéo. Les appels de groupe,
le partage d’écran, la recherche, le blocage, le signalement et les fichiers
partagés restent accessibles dans les écrans existants.

Les fichiers MP4, MOV, MP3, M4A et WAV peuvent être joints, dans la limite de
25 Mo. Ils sont accessibles dans les fichiers partagés.

## Supabase

La migration `20261221_avatar_designs.sql` est déjà appliquée au projet COLOMBE.
Pour les pièces jointes audio et vidéo, ajouter les types MIME correspondants
aux types autorisés du bucket privé `colombe-files` via l’API Storage ou le
tableau de bord Supabase, en conservant les types existants.
Les politiques de conversation, Storage et Realtime doivent être actives.
Les appels nécessitent des autorisations micro et caméra et une configuration
TURN adaptée aux réseaux des participants.

## Compilation

Depuis la racine Flutter, exécuter `flutter pub get`, puis
`flutter build apk --release` ou `flutter build windows --release`.
Windows nécessite Visual Studio avec la charge de travail de développement
de bureau C++. Distribuer le dossier Release Windows complet.
Pour une mise à jour Android distribuée, signer avec la même clé que la version
installée. La configuration locale par défaut utilise une clé de débogage.

La livraison ne comprend pas encore les accusés de lecture par destinataire,
les messages vocaux enregistrés, les réactions, l’édition pour tous, les
statuts éphémères ni le chiffrement de bout en bout.
