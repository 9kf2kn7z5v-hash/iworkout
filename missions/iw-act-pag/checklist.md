# Checklist IW-ACT-PAG — Pagination automatique onglet Activités

## Comportement attendu
- [x] 30 activités les plus récentes chargées à l'ouverture (première page `fetch_activity_page(before: nil, limit: 30)`).
- [x] Tri date décroissante, toutes sources HealthKit confondues (`merge_and_sort` conservé ; lecteur sans filtre de fenêtre temporelle).
- [x] Chargement auto des 30 suivantes en approche du bas de liste (`reveal_activity_card` sur `onAppear` des cartes).
- [x] Anticipation depuis les 5 dernières entrées affichées (`prefetchThreshold = 5`).
- [x] Ajout en fin de liste sans réinitialisation ni saut de scroll (append dans `healthWorkouts`, LazyVStack existant, identités stables).
- [x] Aucun bouton « Charger plus ».
- [x] Indicateur discret uniquement si nécessaire (`loading_footer` visible seulement pendant `activities_is_loading`).
- [x] Arrêt auto quand tout est récupéré (page incomplète → `hasMore = false` ; page sans nouveauté → arrêt anti-boucle).

## Contraintes techniques
- [x] Vraie pagination des requêtes HealthKit : `HKSampleQueryDescriptor` avec prédicat `startDate <= borne` + `limit` par page (aucun découpage en mémoire d'un chargement intégral).
- [x] `LazyVStack` (déjà en place, conservée).
- [x] Requêtes concurrentes empêchées (garde `activities_is_loading` sur MainActor) et doublons écartés par UUID HealthKit (`activities_loaded_ids`, règle pure `ActivityPagination.apply_page` testée).
- [x] Données détaillées chargées qu'à l'ouverture de la fiche (`load_full_workout` + cache `enrichedWorkouts` ; relecture ciblée ±1 j via `fetch_workout`).
- [x] Filtres préservés, pagination réinitialisée au changement (`onChange(of: filter)` → `reset_activity_pagination`, garde de génération anti course).
- [x] Position de défilement préservée au retour d'une fiche (NavigationStack conservé ; le détail ne mutue pas la liste, cache séparé).
- [x] Swift 6 / concurrence stricte (compilation `-swift-version 6` OK ; types Sendable explicites).
- [x] Statistiques globales non régressées (elles exploitent `model.sessions`, store local intégral — non modifié ; tests hôte verts).

## Vérifications
- [x] Commit de référence avant intervention : `3eb9d75`.
- [x] Compilation Swift 6 strict (iOS + watchOS) : OK.
- [x] Tests hôte : 320/320 (dont 6 nouveaux `ActivityPaginationTests`).
- [x] Suite UI simulateur iPhone 17 (20 tests) : 20/20, TEST SUCCEEDED (607 s),
  relancée sur le binaire FINAL (corrective du reset incluse) : 20/20 (601 s).
- [x] Corrective trouvée à la relecture : reset de pagination asynchrone piloté
  par l'accès Santé (état chargé conservé si refus/indisponible — aucune perte
  de liste) ; recompilation + tests hôte revus OK.
- [x] Rapport synthétique (`project-management/ui/IW-ACT-PAG/RAPPORT.md`) + checkpoint final COMPLETED.
- [ ] Recette appareil physique avec données Santé réelles (utilisateur, non exigée par le mandat).
