# Rapport final — Mission iWorkout v2-analysis (phases F + G)

## Status

TERMINÉ (livraison fonctionnelle) ; commit des fichiers phase F en attente de demande explicite.

## Objective

Rendre visibles sur l'iPhone toutes les données et analyses produites par les phases A–E : onglet Course en direct, détail de séance organisé en sections, graphiques synchronisés, comparaisons, statistiques étendues, exports et réglages TRIMP/unités — sans toucher aux mécanismes de suivi existants.

## Repository state

- Branche `main`, HEAD `ec3480d` (16/12 09:24) + modifications phase F non commitées.
- `origin` = repo bare local `~/git-backups/iWorkout.git` (à jour au 09:24, avant la phase F).
- Working tree : 11 fichiers modifiés, 6 nouveaux (hors logs de build).

## Files

### Nouveaux fichiers

| Fichier | Rôle |
|---|---|
| `Shared/Metrics/FleetExtendedStats.swift` | Statistiques étendues pures : records distances standards (interpolés), meilleur km, plus longue distance/durée, vitesse moyenne max, fenêtres 7/28 j (distance, allure, TRIMP sommé, ratio aigu/chronique), semaines actives sur 8 semaines |
| `Tests/iWorkoutSharedTests/FleetExtendedStatsTests.swift` | 7 tests (fenêtres, meilleur temps, TRIMP Banister ≈ 16,7 pour 10 min à 150 bpm, ratio = 4, FC absente → nil, régularité, records globaux) |
| `iOS/RunTabView.swift` | Onglet « Course » : live (grandes métriques, vitesses/allures, zone, cadence, pas, puissance, température, batteries montre+iPhone, carte, commandes pause/reprise/arrêt, état de sync) et idle (info démarrage sur montre, dernières séances, configuration) |
| `iOS/SynchronizedChartsView.swift` | Graphiques FC / allure-vitesse / cadence / puissance avec curseur synchronisé, axe temps ou distance, bascule explicite allure ↔ vitesse, axe Y inversé pour l'allure, données préparées et décimées |
| `iOS/SessionAnalysisSections.swift` | Sections Performance (splits réels + temps standards + régularité), Physiologie (zones, dérive FC, découplage, TRIMP total/km/min/zone), Biomécanique, Environnement (météo multi-instantanés + vent relatif axial), Technique (appareil, batteries, connectivité, qualité par métrique), Média (observés + limitation documentée), Récupération (nuit, FC/HRV, baselines, disclaimer) |
| `iOS/SessionComparisonView.swift` | Comparaison 2 séances : 14 métriques côte à côte + splits A/B/écart |

### Fichiers modifiés

| Fichier | Changement |
|---|---|
| `iOS/SessionDetailIOSView.swift` | Réécrit : 9 sections, résumé étendu (VO2max à la date, D+, pas, vitesse moy.), carte colorée par allure ou FC, profil altimétrique, toolbar export GPX/CSV/JSON (ShareLink) + recalcul manuel |
| `iOS/ContentView.swift` | Ajout onglet « Course » (premier) |
| `iOS/HistoryListView.swift` | Bouton « Comparer » dans la barre d'outils (désactivé si < 2 séances) |
| `iOS/StatsView.swift` | Sections Records et Charge/régularité (calcul en `.task`, hors rendu initial) |
| `iOS/SettingsView.swift` | Sections TRIMP (FC repos 40–120, FC max 120–220, sexe Banister) et Unités (métrique/impérial) |
| `Shared/Sync/SyncMessage.swift` | `LiveSessionSnapshot` + 4 champs optionnels rétrocompatibles : cadenceSpm, totalSteps, watchBatteryPercent, temperatureCelsius |
| `Shared/Engine/WorkoutEngine.swift` | `publish_live_snapshot` remplit les 4 nouveaux champs (données réelles du moteur uniquement) |
| `Shared/Metrics/TrimpCalculator.swift` | Correction bug latent : crash `0..<(count-1)` sur série de FC vide (détecté par les nouveaux tests) |
| `iWorkout.xcodeproj/project.pbxproj` | Régénéré (xcodegen) pour intégrer les nouveaux fichiers |
| `TASK_STATE.md`, `missions/iworkout-v2-analysis/checkpoint.json` | Mémoire opérationnelle à jour |

## Formules (rappel des calculs consommés par l'UI)

- Splits : interpolation exacte au franchissement du seuil sur la série de distance cumulée (jamais durée totale ÷ nombre de km).
- Allure/vitesse : `pace_s_per_km = t / d` ; `speed_kmh = 3600 / pace` ; conversions impériales exactes (1 mi = 1,609344 km).
- Dérive FC : `(hr2 − hr1) / hr1 × 100` ; découplage : `(eff1 − eff2) / eff1 × 100` avec `eff = vitesse/FC` ou `puissance/FC`.
- TRIMP Banister : `Σ durée_min × HRR × 0,64 × exp(1,92 × HRR)` (H/F), HRR = (FC − FC repos)/(FC max − FC repos), échantillons invalides exclus.
- Ratio aigu/chronique : `(TRIMP7/7) / (TRIMP28/28)` — indicateur, jamais un diagnostic.
- Vent relatif : `along = v_vent × cos(angle_vent_vers − cap)` (> 0 favorable), cap lissé.
- Batteries : `delta = fin − départ` affichée signée ; consommation observée, non attribuable précisément à l'app.

## Validation (Evidence)

- `compile-check.sh` : exit 0 — framework iOS 17 + watchOS 10, app iOS, extension watch, Swift 6 strict. **DIRECT_IMPLEMENTATION**
- `run-host-tests.sh` : **206/206 tests verts** (dont 7 nouveaux FleetExtendedStats). **DIRECT_IMPLEMENTATION**
- `xcodebuild -scheme iWorkout` (simulateur iOS + appareil) : BUILD SUCCEEDED. **DIRECT_IMPLEMENTATION**
- `xcodebuild -scheme iWorkout-Watch` (watchOS) : BUILD SUCCEEDED. **DIRECT_IMPLEMENTATION**
- Installation + lancement vérifiés sur iPhone 16 Pro (devicectl) et Apple Watch Series 7 (install-watch.sh). **DIRECT_IMPLEMENTATION**
- Vérification visuelle des écrans sur l'appareil : **à faire par l'utilisateur** (l'agent ne peut pas observer l'écran).

## Sécurité / Confidentialité

- Aucun secret, credential ou contenu `.env` lu, affiché ou commité. **CONFIDENTIALITY_REVIEW=PASS**
- Données de test synthétiques uniquement ; aucune donnée métier réelle dans le rapport.

## Problèmes restants / limitations

1. Séances enregistrées **avant** ce build n'ont pas les nouvelles données brutes (pas, appareil, connectivité, batterie) : les sections correspondantes affichent « indisponibles » (comportement voulu, jamais de valeur inventée).
2. iPhone ne démarre pas de séance (architecture : enregistrement sur la montre) ; écran idle informatif.
3. Marqueurs de tour/événements : non supportés par le protocole moteur → absents de l'UI.
4. Biomécanique avancée (contact au sol, oscillation verticale, balance G/D) : non fournie par les capteurs Apple → signalée indisponible.
5. Médias : centre Now Playing uniquement (limitation API publique iOS/watchOS documentée dans l'UI).
6. Export FIT non implémenté (aucune implémentation fiable intégrée) → non affiché comme disponible.
7. Live Activity hors périmètre (extension WidgetKit + app group requis).

## Étapes pour tester sur matériel réel

1. Ouvrir l'app sur l'iPhone : l'onglet « Course » doit être le premier onglet.
2. Démarrer une course sur l'Apple Watch : l'onglet Course passe en live (~5 s après le démarrage) ; vérifier pause/reprise/arrêt depuis l'iPhone.
3. Arrêter la course sur la montre : l'historique se met à jour ; ouvrir la séance → sections complètes (splits, dérive, TRIMP, récupération si la nuit est fermée).
4. Tester les exports (GPX/CSV/JSON) via le menu de la barre d'outils du détail.
5. Comparer deux séances depuis l'historique ; consulter Statistiques (records + charge 7/28 j).
6. Changer les unités en impérial dans Réglages : allures en min/mi, vitesses en mph partout.
7. Recalcul manuel d'une analyse (bouton flèche circulaire) après modification des paramètres TRIMP.

## Git summary

- Commits existants : `0171082` + `ec3480d` (16/12 09:24), poussés vers origin local.
- Modifications phase F : **non commitées** (en attente de demande explicite de l'utilisateur).

Mission work has stopped. No next mission was started.
