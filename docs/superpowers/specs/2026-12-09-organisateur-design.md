# Organisateur de réunions : conception

Date : 09/12/2026. Projet : Notes Réunion (appli Mac SwiftUI, usage personnel de Romain).

## Intention

Aujourd'hui la bibliothèque est une seule liste de notes triée par date, « comme Notes, en fouillis ». Avec des dizaines de réunions par mois, Romain ne retrouve plus rien. Il veut un rangement intégré à l'appli, après la réunion : créer des projets, renommer, ranger par client, retrouver par date. Ce chantier passe avant le design visuel de l'appli.

## Objectifs

1. Ranger chaque note dans un projet, chaque projet sous un client ou dans « Interne » (projets sans client).
2. Créer, renommer, supprimer des clients et des projets dans la bibliothèque.
3. Renommer une note (son titre).
4. Retrouver par client, par projet et par date : dans un projet, les notes sont triées de la plus récente à la plus ancienne ; une vue « Récentes » garde la liste chronologique complète d'aujourd'hui.
5. Ranger sans effort : Claude, qui lit déjà la réunion pour la synthèse, propose un client et un projet ; Romain valide en un clic ou corrige.

## Hors périmètre (V1)

1. Préparation avant la réunion (ordre du jour, points en suspens du rendez-vous précédent).
2. Suivi des actions d'une réunion à l'autre.
3. Projet partagé entre plusieurs clients, étiquettes libres, sous-projets.
4. Choisir le projet dans le panneau avant d'enregistrer.
5. Le design visuel de l'appli (chantier suivant).

## À éviter absolument

1. Perdre ou déplacer une note sur le disque à cause du rangement.
2. Casser la file de traitement (elle repère les notes par leur dossier daté).
3. Ranger en silence une note chez le mauvais client : la proposition de Claude n'est jamais appliquée sans le clic de Romain.
4. Supprimer une note en supprimant un client ou un projet.

## Contraintes

1. SwiftUI natif, macOS, 8 Go de RAM ; aucune nouvelle dépendance.
2. Le dossier `notes/<date>/` et son contenu ne changent pas de place ; les 55 tests restent verts.
3. `modele-synthese.md` est une copie éditable par Romain, jamais écrasée : une nouvelle consigne ne peut pas compter sur lui.
4. `claude -p --safe-mode` (décision active 2) ; aucun appel Claude en plus pour le rangement.
5. Les notes existantes (3 aujourd'hui) arrivent dans « À ranger », sans migration.

## Approches

| Approche | Gain | Coût |
|---|---|---|
| Étiquettes dans la note (retenue) | rien ne bouge sur le disque | rangement visible seulement dans l'appli |
| Vrais dossiers Client/Projet | rangement visible dans le Finder | renommer ou déplacer bouge l'audio, casse la file |
| Base de données (SwiftData, SQLite) | requêtes riches | trop lourd pour trois champs |

Retenue : étiquettes. Choix de Claude, Romain ayant laissé le choix technique. Raison : un renommage n'écrit qu'un petit fichier JSON, aucune note ne peut se perdre, la file de traitement n'est pas touchée.

## Ce que Romain a décidé

1. Rangement après la réunion : projets, renommage, rangement par client, tri par date.
2. Structure : un client contient des projets ; une zone « Interne » contient les projets sans client.
3. Barre latérale en arbre, comme le Finder, avec une entrée « À ranger » en haut (schéma validé) :

```
📥 À ranger (2)
🕒 Récentes
👤 Boulangerie Martin
   📁 Site web
      9 déc.  Point maquette
      2 déc.  Lancement
   📁 SEO
👤 ClientA
   📁 Automatisation mails
🏠 Interne
   📁 Formation IA
```

## Conception

### Données

1. `~/Library/Application Support/NotesReunion/organisation.json` (à côté de `notes/`, pas dedans) :
   `{"clients": [{"id": "<uuid>", "nom": "…"}], "projets": [{"id": "<uuid>", "nom": "…", "client": "<uuid> ou null"}]}`. Identifiants UUID : un renommage ne touche aucune note. Écriture atomique (fichier temporaire puis remplacement).
2. `meta.json` de chaque note gagne trois champs optionnels (anciennes notes lisibles telles quelles) :
   1. `projet` : UUID du projet, absent = « À ranger » ;
   2. `titreManuel` : vrai quand Romain a renommé la note ; « Rédiger à nouveau » ne remplace alors plus le titre ;
   3. `suggestion` : `{"client": "…", "projet": "…"}`, noms proposés par Claude, effacée une fois la note rangée.
3. Un projet dont l'UUID n'existe plus (fichier abîmé, suppression) : la note retombe dans « À ranger ».

### Proposition de rangement par Claude

1. Pendant la synthèse, dans le même appel : l'appli ajoute à l'entrée (pas au modèle éditable) une consigne courte, gérée par le code, et la liste des clients et projets existants. Claude termine sa réponse par une ligne `<!-- rangement: client=… ; projet=… -->`, en reprenant un nom existant quand la réunion en parle, sinon un nom nouveau court, ou `client=Interne`.
2. L'appli retire cette ligne de la synthèse avant le rendu et l'enregistre dans `suggestion`. Ligne absente ou illisible : pas de suggestion, la note reste « À ranger » sans erreur.
3. Dans « À ranger », chaque note montre la proposition : « Ranger dans Boulangerie Martin › Site web ? » avec [Ranger] et [Choisir…]. Si le client ou le projet n'existe pas, [Ranger] les crée. [Choisir…] ouvre la liste des projets.

### Bibliothèque

1. Barre latérale en arbre (schéma ci-dessus) : « À ranger » (avec le nombre), « Récentes » (toutes les notes par date, comportement actuel), puis les clients par ordre alphabétique, leurs projets, les notes de chaque projet par date décroissante ; « Interne » en dernier. Clients et projets se replient ; l'état replié est retenu.
2. Créer : bouton + en bas de la barre latérale (Nouveau client, Nouveau projet ; le projet est créé dans le client sélectionné, ou dans Interne).
3. Renommer : double-clic ou menu contextuel « Renommer » sur une note, un projet ou un client ; édition sur place.
4. Ranger : glisser une note sur un projet, ou menu contextuel « Déplacer vers… ». Une note peut revenir dans « À ranger ».
5. Supprimer un projet ou un client : confirmation qui dit combien de notes retournent dans « À ranger » ; les notes ne sont jamais supprimées.
6. Recherche : le champ actuel garde sa recherche plein texte ; pendant une recherche, l'arbre laisse place à une liste plate des résultats, chacun avec son chemin « Client › Projet ».
7. En-tête de la note : le chemin « Client › Projet » au-dessus du titre (dans la barre de la fenêtre, pas dans `note.html`), cliquable pour changer de projet.
8. Renommer une note met à jour `meta.titre` et le titre de `note.html` par le rendu local existant, sans appel à Claude.

### Règles précisées après relecture (choix de Claude)

1. Écritures concurrentes de `meta.json` : la chaîne de traitement relit `meta.json` juste avant chacune de ses écritures et ne modifie que ses propres champs (`etat`, `titre` si `titreManuel` est faux, `duree`, `erreur`, `suggestion`) ; la bibliothèque fait de même pour `projet`, `titre`, `titreManuel`. Ranger ou renommer une note en cours de traitement est donc sûr.
2. La ligne `rangement` n'est demandée que dans l'appel final de synthèse (pas dans les morceaux des longues réunions). Elle est retirée avant l'écriture de `synthese.md` : elle n'apparaît ni dans le Markdown ni dans la page.
3. La consigne de rangement et la liste des noms existants sont ajoutées à la fin du texte envoyé à Claude dans l'appel final (le rédacteur prend la consigne sous forme de fichier, et `modele-synthese.md` n'est pas modifié) ; `ConfigTraitement` reçoit une fonction qui fournit l'organisation à jour.
4. « Rédiger à nouveau » : une note déjà rangée ne reçoit pas de nouvelle suggestion ; une note « À ranger » en reçoit une nouvelle, qui remplace l'ancienne.
5. Noms : la correspondance entre la proposition de Claude et les noms existants ignore la casse et les accents. Deux clients ne peuvent pas porter le même nom, ni deux projets du même client (création et renommage refusés avec un message, ou proposition rattachée au nom existant). `client=Interne` range le projet dans Interne (client nul).
6. Notes pas encore prêtes (en file, en transcription, en échec) : visibles dans « À ranger » et « Récentes » comme aujourd'hui, avec leur état ; elles peuvent être rangées et renommées à tout moment.
7. Titre renommé à la main : il reste aussi dans `note.html` après « Rédiger à nouveau ».

## Laissé au constructeur

1. Composants SwiftUI (`List` avec `OutlineGroup` ou `DisclosureGroup`, `draggable`/`dropDestination`).
2. Découpage du code : un module `Organisation` testable dans `NotesCore` (lecture, écriture, renommage, suppression, application d'une suggestion, analyse de la ligne `rangement`), les vues dans `NotesReunion`.
3. Texte exact de la consigne de rangement, dans la limite des règles ci-dessus.
4. Tests : TDD sur `Organisation` et l'analyse de la ligne `rangement` ; vérification visuelle par captures de la bibliothèque.
