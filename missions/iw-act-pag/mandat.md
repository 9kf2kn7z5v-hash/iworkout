# Mandat IW-ACT-PAG — Pagination automatique de l'onglet Activités

Mandat utilisateur (21/12/2026), conservé intégralement :

Implémente un mécanisme de pagination automatique (infinite scroll) dans l’onglet
**Activités** de l’application iPhone.

### Comportement attendu

- Charger uniquement les 30 activités les plus récentes à l’ouverture.
- Trier les activités par date décroissante, toutes sources HealthKit confondues.
- Lorsque l’utilisateur approche du bas de la liste, charger automatiquement les 30 activités suivantes.
- Anticiper le chargement à partir des 5 dernières activités affichées pour garantir une navigation fluide.
- Ajouter les activités à la liste existante sans réinitialiser celle-ci ni modifier la position du scroll.
- Ne proposer aucun bouton « Charger plus ».
- Afficher un indicateur de chargement discret uniquement si nécessaire.
- Arrêter automatiquement la pagination lorsque toutes les activités ont été récupérées.

### Contraintes techniques

- Utiliser une véritable pagination des requêtes HealthKit, et non un chargement intégral suivi d’un découpage en mémoire.
- Utiliser une `LazyVStack` ou un composant SwiftUI natif équivalent.
- Empêcher les requêtes concurrentes et les doublons en utilisant les UUID HealthKit.
- Ne charger les données détaillées d’une activité qu’à l’ouverture de sa fiche.
- Préserver les filtres existants et réinitialiser correctement la pagination lorsqu’ils changent.
- Préserver la position de défilement lors du retour depuis une fiche d’activité.
- Respecter Swift 6 et la concurrence stricte.
- Ne provoquer aucune régression sur les statistiques globales, qui doivent continuer à exploiter l’intégralité de l’historique.

Effectuer un commit avant intervention, tester le comportement et produire un rapport synthétique.

## Décisions d'interprétation

- « Toutes sources HealthKit confondues » = tri date décroissante de la liste
  unifiée (séances iWorkout locales + activités Santé de toutes sources externes) ;
  la pagination s'applique à la lecture HealthKit (les séances locales proviennent
  du store local, déjà intégral).
- Le détail complet (courbe FC, tracé GPS, séries, VO2max) n'est lu que à
  l'ouverture de la fiche ; la liste ne porte que des résumés (statistiques
  embarquées du HKWorkout, sans requête complémentaire).
- L'import Santé importe les pages déjà chargées ; les détails complets sont lus
  avant conversion en séance (comportement d'avant conservé : séances importées
  complètes, jamais tronquées).
