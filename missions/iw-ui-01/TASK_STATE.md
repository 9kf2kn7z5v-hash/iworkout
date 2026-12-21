# TASK_STATE — IW-UI-01 (refonte graphique iPhone)

État : **TERMINÉ** (en attente du commit final et de l'archive de revue).

## Livrables produits

| Livrable | État |
|---|---|
| Charte centralisée (`iOS/IWTheme.swift`) + composants (`iOS/DesignComponents.swift`) | Fait |
| 4 onglets charte (Accueil / Activités / Statistiques / Réglages) | Fait |
| Détail de séance réordonné (ordre imposé, carte 210 pt, aucune info supprimée) | Fait |
| Sections d'analyse re-stylées (performance, cardiaque, biomécanique, météo, qualité, médias, sommeil) | Fait |
| Statistiques (période, synthèse, barres, tendances, VO2max, records, charge) | Fait |
| Réglages (Form, 6 groupes) | Fait |
| Suivi live restylé + bandeau sur l'accueil | Fait |
| Comparaison + détail activité Santé re-stylés | Fait |
| Captures AVANT (9 clair + 9 sombre) depuis `42ac7f3` | Fait |
| Captures APRÈS (11 clair + 11 sombre) | Fait |
| Suite XCUITest `iWorkoutUITests` (7 tests) | Fait, 7/7 verts x2 modes |
| Tests hôte | Fait, 259/259 verts |
| Rapports CHARTE-GRAPHIQUE / COMPOSANTS / MODIFICATIONS / TESTS | Fait |
| Archive `iWorkout-IW-UI-01-review.zip` (liste blanche) | À produire |
| Commit final | À faire |

## Vérifications exécutées

- Build simulateur iPhone 17 : BUILD SUCCEEDED (Swift 6 strict).
- `bash scripts/run-host-tests.sh` : 259 tests / 50 suites passés.
- `xcodebuild test -only-testing:iWorkoutUITests` : 7/7 passés, mode clair ET sombre.
- Inspection visuelle des 22 captures « after » (clair + sombre) : conformes charte.

## Anomalies corrigées pendant la phase captures

1. Le swipe de test panoramique la carte interactive du détail au lieu de
   faire défiler la page → carte non interactive en mode vérification
   uniquement (`allowsHitTesting` conditionné à l'argument de démo).
2. Les identifiants d'accessibilité posés sur le contenu des liens de
   navigation étaient concaténés par SwiftUI dans l'arbre XCUITest →
   identifiés posés sur les liens eux-mêmes (`live-banner`, `activity-card`).
3. `safeAreaInset(edge: .top)` combiné à `NavigationStack` masquait le titre
   large (Statistiques, Activités) → sélecteurs déplacés en tête du contenu.
4. Miniatures de parcours à fond blanc figé en mode sombre → fond résolu dans
   l'environnement (clair/sombre) et inclus dans la clé de cache.
5. Divers ternaires remplacés par des if/else explicites (règle maison).

## Décisions

- Référence avant modification : commit `42ac7f3`.
- Données de capture : semis déterministe DANS l'app, opt-in par argument
  (`--demo-sessions seed`) ; jamais en production.
- Apparence des captures forcée par argument (`--demo-appearance`) + fichier
  pilote `/tmp/iw-ui01-appearance` (le runner de tests ne reçoit pas les
  variables d'environnement de xcodebuild).
- Refonte Apple Watch : non commencée, réservée à une mission ultérieure.
- Provisioning/déploiement Watch suspendus par le mandat.

## Prochaine action

Commit final de la branche courante + archive de revue.
