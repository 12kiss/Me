# COLOMBE 0.2.1 : protection des élèves

- Les membres d’une même école se parlent directement.
- Une autre personne envoie une demande de 200 caractères, sans lien ni numéro. Elle est acceptée, refusée ou signalée. Un refus n’est pas annoncé.
- Au plus 10 demandes par jour, et une seule tous les 30 jours vers la même personne.
- Chacun peut refuser toutes les demandes d’inconnus dans Mon compte.
- On trouve un inconnu seulement avec son nom d’utilisateur exact. La liste de tous les comptes n’est plus lisible.
- Le « Groupe COLOMBE » sert aux annonces de la direction. Ses membres ne se voient plus entre eux.
- Une personne bloquée ne peut plus appeler.

Appliquer `backend/migrations/20261224_protection_contacts.sql` avant d’installer l’application 0.2.1.

Limite connue : deux personnes ajoutées au même groupe par un contact commun peuvent y échanger sans demande.
