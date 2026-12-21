# Validation (IW-UI-01-C02)

## 1. Compilation et builds

| Vérification | Résultat |
|---|---|
| Compile-check (framework iOS + watchOS, app iOS, extension watch, Swift 6 strict) | OK |
| Build app iOS, simulateur iPhone 17 (Debug) | OK |
| Tests hôte (baseline 271 tests / 52 suites verts) | **294 tests / 53 suites — tous verts** (23 nouveaux) |
| Suite UI `iWorkoutUITests` (14 tests) | **Clair : 14/14 passés, 43 captures. Sombre : 14/14 passés, 43 captures.** |

Tests hôte ajoutés : `SampleSeriesMathTests` (condensés, cumul, réconciliation,
cadence dérivée, décimation, nuit précédente, segments rognés, réveils,
distance effective, altimétrie v2), importateur riche/idempotence/champs absents,
météo archive (archive API, repli, variables absentes → nil), semis 6 séances,
champs optionnels v1 (`travelDirectionDegrees`).

## 2. Cas de validation (simulateur, mode vérification)

| Cas | Séance | Résultat |
|---|---|---|
| Course 13 km (cas P0 splits) | Fixture de référence « Course 13 km (référence C02) » : distance système 12 500 m < fin de série ~13 200 m, séries complètes, dénivelé HealthKit 180/175 | 14 splits km + fraction finale affichés (avant fix : derniers km sans split) ; D+/D− HealthKit prioritaires ; toutes les cartes alimentées |
| Séance iWorkout complète | Semis « Sortie boucle du matin » | Cartes complètes, mêmes états |
| Séance partielle | Semis « Course coupée (batterie) » | États indisponibles propres (captures `detail_partial`) |
| Ancienne séance Exercice d'Apple | Activité Santé factice (fixture Debug, injectée en mode vérification) | Détail pré-import capturé (`health_detail_*`) ; import idempotent par UUID (test hôte) |

## 3. Matrice métriques — disponible / récupérée / persistée / affichée

Course 13 km (fixture de référence) :

| Métrique | Disponible | Récupérée (requête) | Persistée (champ séance) | Affichée (carte) |
|---|---|---|---|---|
| Distance | 12 500 m déclarée / ~13 200 m série | `allStatistics` + série `distanceWalkingRunning` | `distanceMeters`, `distanceSamples` | Résumé (12,5 km) + note provenance Performance |
| Durée | 1 h 12 | n/a | `totalDuration`, `activeDuration` | Résumé |
| Vitesse | 865 échantillons | `runningSpeed` | `runningSpeedSamples` | Allure/vitesse : min 9,9 / moy 11,0 / max 12,1 km/h |
| Fréquence cardiaque | 865 échantillons | `heartRate` + `allStatistics` | `heartRateSamples`, min/moy/max | FC : 142 / 155 / 168 bpm, courbe, dérive |
| Zones cardiaques | dérivées de la FC | — | `zoneSeconds`, `heartRateZones` | Zones : Z4 23:20 (32 %), Z3 48:45 (68 %), TRIMP 138 |
| Splits | 14 km + fraction | série de distance prioritaire | sidecar d'analyse (v3) | Performance : allure/vitesse/FC/cadence/D+D− par km, meilleur 4'41" / lent 6'19", régularité 91/100, temps standards |
| Cadence | dérivée des pas | `stepCount` (compteur) → dérivée | `cadenceSamples`, min/moy/max | Cadence : 164 / 168 / 172 spm + provenance « calculée depuis les pas… jamais présentée comme mesure directe » |
| Puissance | 865 échantillons | `runningPower` | `powerSamples`, moy/max | Puissance : 203 / 236 / 267 W |
| Biomécanique | foulée, contact, oscillation | `runningStrideLength`, `runningGroundContactTime`, `runningVerticalOscillation` | 3 séries | Biomécanique : pas 1,03–1,07 m, contact 225–230 ms, oscillation 7,2 cm, balance « non fournie par les capteurs Apple » |
| Altimétrie | métadonnées HK 180/175 m | `HKMetadataKeyElevationAscended/Descended` | `hkElevationAscendedMeters/hkDescendedMeters` | Altimétrie : +180 / −175 m (provenance HealthKit), profil GPS, altitudes 30/46 m |
| VO2max | 51,2 mL/(kg·min) | `vo2Max` fenêtre ±120 s | `vo2maxAtDate` | VO2max : 51,2, source healthkit |
| Météo | métadonnées HK (14 °C, 65 %, vent 13 km/h, rafales 22, SO, 1021 hPa, UV 2) | `workout.metadata` (best-effort) | `weather[0]` source `.healthKitMetadata` | Météo : tous champs, précipitations « -- » (jamais un zéro fictif), vent relatif axial |
| Sommeil précédent | aucun épisode (simulateur) | `sleepAnalysis` | `NightDetail` = nil | « Aucun épisode de sommeil significatif trouvé avant la séance » + bouton recalcul |
| Sommeil suivant | fenêtre non fermée (séance à −1 h) | — | — | « La fenêtre de recherche de cette nuit n'est pas encore fermée » |
| Qualité des données | partielle (séance antérieure au schéma v2) | — | sidecar d'analyse | « Métadonnées appareil indisponibles », « Batteries : indisponibles » |

Aucune valeur inventée : tout état absent est signalé explicitement (captures
correspondantes en clair et sombre).

## 4. Captures des 15 cartes (clair + sombre)

Suite `test_14_detail_cards_c02` : défilement carte par carte (identifiants
`card-*`), 18 captures par passe :

`c02_card_01_summary`, `02_parcours`, `02b_parcours_allure`, `02c_parcours_fc`,
`02d_parcours_uni`, `03_allure`, `04_fc`, `05_zones`, `06_performance`,
`07_cadence`, `08_puissance`, `09_biomecanique`, `10_altimetrie`, `11_vo2max`,
`12_meteo`, `13_sommeil_precedent`, `14_sommeil_suivant`, `15_qualite`.

Plus les 25 captures existantes conservées (accueil, activités, détail
complet/partiel, statistiques ×3, réglages, live, sections, détail Santé ×3,
comparaison, impérial ×2, textes agrandis ×2).

Dépôt : `project-management/ui/IW-UI-01-C02/screenshots/{light,dark}/`.

## 5. Fix P0 tracé carte — test Uni → Allure → FC → Uni

Captures `c02_card_02*` (clair et sombre) :
- **Uni** : tracé de base complet (bleu), légende « Tracé complet » seule.
- **Allure** : segments colorés par km (vert 4'32"/km → rouge 6'19"/km),
  tracé de base gris sous-jacent sur les portions sans mesure, légende avec
  bornes réelles.
- **FC** : segments colorés (vert 148 bpm → rouge 164 bpm), même comportement.
- **Retour Uni** : immédiat, tracé complet restauré.

Corrections découvertes pendant cette validation (documentées dans
MODIFICATIONS.md §10) : légende affichant les bornes en mode Uni, et
`allowsHitTesting` posée sur toute la RoutePreview qui désactivait le segmenté
en mode vérification.

## 6. Limites

- Le rendu réel sur appareil physique (HealthKit autorisé, cartes MapKit,
  données de la course 13 km réelle) n'est pas couvert par le simulateur ;
  les fixtures reproduisent les cas limites documentés (P0 splits, priorité
  dénivelé HK, séries condensées).
- Les nuits de sommeil ne sont pas observables en simulateur (pas de données
  Santé) : les états « aucun épisode » et « fenêtre non fermée » sont captés
  et conformes ; la logique de calcul est couverte par les tests hôte
  (`select_previous_night`, `segments_in_episode`, `wake_statistics`).
