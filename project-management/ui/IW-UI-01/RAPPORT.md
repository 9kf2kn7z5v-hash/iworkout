# Rapport de mission IW-UI-01 — Refonte graphique iPhone iWorkout

## Status

**TERMINÉ.** Tous les livrables sont produits et validés ; le commit final et
l'archive de revue clôturent la mission.

## Objective

Refonte graphique complète de l'application iPhone iWorkout (SwiftUI natif)
vers un style sportif premium, avec captures AVANT/APRÈS (clair + sombre),
suite XCUITest de navigation et livrables documentaires. Aucune régression
fonctionnelle ; aucune donnée inventée.

## Repository state

- Branche : `fix/iw-01-deploy-fix`
- Référence avant modification : commit `42ac7f3` (« Référence IW-UI-01 : état
  applicatif avant refonte graphique iPhone »)
- Tout le travail de la mission est contenu dans le commit final qui suit cette référence.

## Structure des livrables

```
project-management/ui/IW-UI-01/
├── CHARTE-GRAPHIQUE.md      tokens palette / dimensions / typographie
├── COMPOSANTS.md            composants et écrans de la refonte
├── MODIFICATIONS.md         modifications fichier par fichier + décisions
├── TESTS.md                 tests hôte, suite UI, captures, contrôle visuel
├── RAPPORT.md               ce rapport
└── screenshots/
    ├── before/{light,dark}/ 9 captures (UI d'origine sur 42ac7f3)
    └── after/{light,dark}/ 11 captures (refonte)
missions/iw-ui-01/
├── TASK_STATE.md
└── checkpoint.json
```

## Files

Nouveaux : `iOS/IWTheme.swift`, `iOS/DesignComponents.swift`,
`iOS/HomeView.swift`, `iOS/ActivitiesView.swift`, `iOS/LiveSessionView.swift`,
`iOS/StatsDashboardView.swift`, `iOS/DemoSessionSeeding.swift`,
`Tests/iWorkoutUITests/ScreensUITests.swift`.
Réécrits/re-stylés : `iOS/ContentView.swift`, `iOS/SessionDetailIOSView.swift`,
`iOS/SessionAnalysisSections.swift`, `iOS/SynchronizedChartsView.swift`,
`iOS/SettingsView.swift`, `iOS/HealthWorkoutDetailIOSView.swift`,
`iOS/SessionComparisonView.swift`.
Supprimés : `iOS/RunTabView.swift`, `iOS/HistoryListView.swift`,
`iOS/StatsView.swift`.
Infra vérification : `iOS/LaunchArguments.swift`, `iOS/PhoneAppModel.swift`,
`iOS/iWorkoutApp.swift`, `project.yml`, projet Xcode (cible de tests UI).

## Evidence

| Affirmation | Niveau |
|---|---|
| Build simulateur iPhone 17 réussi (Swift 6 strict) | DIRECT_IMPLEMENTATION |
| Tests hôte 259/259 passés après les dernières modifications | DIRECT_IMPLEMENTATION |
| Suite UI 7/7 passés, clair et sombre, 11 captures/passe | DIRECT_IMPLEMENTATION |
| Captures AVANT exécutées sur worktree détaché à 42ac7f3 | DIRECT_IMPLEMENTATION |
| Conformité visuelle des 22 captures « after » | DIRECT_IMPLEMENTATION (inspection manuelle image par image) |
| Comportement de production inchangé sans arguments de démo | INFERRED (chemin conditionné aux arguments ; non testé sur appareil physique) |

## Validation

- Build : BUILD SUCCEEDED.
- Tests hôte : 259 tests / 50 suites passés.
- Tests UI : 7/7 passés × 2 modes ; captures récupérées et inspectées.
- Charte respectée : tokens centralisés, couleurs métriques stables, états
  indisponibles compacts sans valeur inventée, zones tactiles ≥ 44 pt.
- Périmètre : aucun service/calculateur modifié, schéma de séance v2 intact,
  provisioning inchangé, données historiques préservées.

## Security & Confidentiality

- Aucun secret, credential ou clé dans les livrables ni dans l'archive.
- Données des captures synthétiques (semis déterministe opt-in) ; tracé
  générique ; aucune donnée réelle d'utilisateur.
- Archive de revue : liste blanche stricte (rapports, captures, checkpoint,
  TASK_STATE) ; aucun code source, configuration ou log brut inclus.
- `CONFIDENTIALITY_REVIEW=PASS`

## Problems (corrigés pendant la mission)

1. Swipe de test capté par la carte interactive du détail → carte non
   interactive en mode vérification uniquement.
2. Identifiants d'accessibilité concaténés par SwiftUI dans les liens de
   navigation → posés sur les liens eux-mêmes.
3. `safeAreaInset(top)` masquait les titres larges (Statistiques, Activités)
   → sélecteurs déplacés en tête du contenu.
4. Miniatures de parcours à fond blanc figé en sombre → fond résolu dans
   l'environnement, clé de cache mise à jour.
5. Ternaires remplacés par des if/else explicites (règle maison).

## Decisions

- Semis déterministe dans l'app (opt-in) plutôt qu'injection externe :
  contournement fiable du conteneur instable du simulateur.
- Apparence forcée par argument + fichier pilote pour le runner de tests.
- Synchronisation (Réglages) : lignes descriptives factuelles (pas d'API de
  statut public), aucune donnée inventée.
- Refonte Apple Watch reportée à une mission ultérieure (validation d'abord).

## Risks

- Le rendu réel sur appareil physique (cartes MapKit, HealthKit autorisées)
  n'a pas été revu en conditions réelles ; les captures simulées couvrent la
  charte et la navigation.
- La refonte Watch reste à planifier.

## Next mission

Refonte graphique Apple Watch (à lancer après validation de la présente).

## Git summary

Un commit final sur `fix/iw-01-deploy-fix`, parent `42ac7f3`, contenant
l'intégralité des fichiers listés ci-dessus plus les livrables documentaires.
Aucune opération distante.

Mission work has stopped. No next mission was started.
