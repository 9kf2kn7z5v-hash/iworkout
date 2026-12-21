# Modifications (IW-UI-01-C02)

Référentiel : commit de référence `1fd1586` (état post-C01), branche
`fix/iw-01-deploy-fix`. Provisioning inchangé.

## 1. Densité de l'interface (IWTheme)

Tokens densifiés dans `iOS/IWTheme.swift` : valeur principale 31 pt (plage
30–32), valeurs secondaires 20 pt (plage 19–22), titres de section 16 pt
semibold (plage 16–17), libellés 12/13 pt, padding cartes 12 pt, espacement
sections 14 pt, espacement éléments 8 pt, arrondis 12 pt, marges H 14 pt.
Dynamic Type conservé (`Font.system`) ; zones tactiles 44 pt conservées.
Appliqué à toute l'app iPhone via les tokens (Accueil, Activités,
Statistiques, Réglages, Comparaison, détail Santé importé) ; l'écran live
conserve ses grandes valeurs (22 pt, déjà dans la plage secondaire).

## 2. Détail de séance — 15 cartes indépendantes

Nouveau fichier `iOS/SessionDetailCards.swift` : Résumé, Parcours,
Allure/vitesse, FC, Zones cardiaques, Performance/splits, Cadence, Puissance,
Biomécanique, Altimétrie, VO2max, Météo, Sommeil précédent, Sommeil suivant +
récupération, Qualité des données. Chaque carte : titre + icône sémantique,
indicateurs, graphique, min/moyenne/max, provenance. Colonnes de métriques
sans fond individuel (plus de mini-cartes imbriquées) : `MetricChartContent`
(composable, sans fond) + `MetricChartCard` (wrapper SectionCard + provenance).
Corps du détail réordonné dans `iOS/SessionDetailIOSView.swift` (ordre imposé,
ancres de navigation rapide conservées) ; identifiants de capture `card-*`
sur chaque carte.

Supprimés (remplacés) : `iOS/SynchronizedChartsView.swift` (graphiques
synchronisés remplacés par les cartes dédiées), `HeartRateZoneBar`
(histogramme horizontal Z5→Z1 à l'identifiant). `iw_chart_style` déplacé
dans `iOS/DesignComponents.swift`.

Enrichissements sans perte d'information : facteur d'influence (dérive FC),
TRIMP/km + TRIMP/min, cadence min/max, foulée 2 pas + pas estimés + note de
balance, écarts aux baselines 7/28 nuits + autres nuits + disclaimer
(nuit suivante uniquement).

## 3. Lecture HealthKit étendue (audit §3)

- `HealthKitAuthorization.read_types()` : ajout de `runningSpeed`, `stepCount`,
  `runningGroundContactTime`, `runningVerticalOscillation`,
  `heartRateVariabilitySDNN`, `respiratoryRate`, `oxygenSaturation`,
  `appleSleepingWristTemperature`.
- `HealthKitActivityReader.make_health_workout` : métadonnées du workout
  (dénivelé asc/desc via clés SDK, nom/commentaire via littéraux officiels
  documentés — clés non exposées en constantes par le SDK 27.3, météo
  best-effort multi-clés sans zéro fictif) + 7 séries de course.
- Échantillons condensés/agrégés : nouveau module pur
  `Shared/Metrics/SampleSeriesMath.swift` (aplatissement avec gestion des
  chevauchements, compteurs d'intervalle placés en fin d'intervalle,
  réconciliation avec le total déclaré ±25 % ou 50 m, cadence dérivée des pas
  cumulés avec pauses écartées, décimation conservant le dernier point).
- Unités sans fabrique dédiée : `HKUnit(from: "ms")`, `HKUnit(from: "mm")` ;
  oscillation verticale stockée en mm, affichée en cm.
- Prédicats de date au format `argumentArray` (les `Date` ne sont pas CVarArg).

## 4. Importateur (anciennes séances)

`Shared/Models/HealthWorkoutImporter.swift` v1 : mapping complet des séries
(vitesse, puissance, foulée, contact, oscillation, pas, distance), totalSteps,
allure moyenne de pas, cadence **dérivée** (jamais présentée comme mesure
directe), métadonnées dénivelé → champs HK dédiés, météo source en fallback,
nom/commentaire de la source. Idempotence par UUID (test hôte).
`RunningSession` / `HealthWorkout` : champs optionnels rétrocompatibles
(`decodeIfPresent`).

## 5. Altimétrie (ElevationAnalyzer v2)

Priorité métadonnées HealthKit (`hkAscendedMeters/hkDescendedMeters`) sur
l'estimation GPS ; jamais de remplacement d'un dénivelé HK disponible.
Profil, altitudes min/max et pentes restent issus du GPS. Champ
`elevationSource` (`.healthKit` / `.calculated`) affiché dans la carte.
`formulaVersion = 2`.

## 6. Splits (fix P0 course 13 km)

Diagnostic : distance système déclarée < fin de la série effective → seuils
kilométriques non franchis. Correction : total effectif = max(déclarée, fin de
série) — `DistanceSeriesResolver.effective_total_meters` — utilisé par le
calculateur de splits et les temps standards ; garde défensive dans
`SplitCalculator.compute_fixed_splits`. Série de distance HealthKit
prioritaire, repli tracé GPS avec provenance affichée. Pauses et durée active
inchangées.

## 7. Zones cardiaques

Histogramme horizontal 5 lignes (Z5→Z1) : nom + bornes bpm, barre
proportionnelle couleur charte, temps, pourcentage, échelle commune ;
intervalles non classifiables affichés si couverture incomplète.
Remplace `HeartRateZoneBar`.

## 8. Météo

`Shared/Weather/ArchiveWeatherService.swift` réécrit : API Historical Weather
officielle (`archive-api.open-meteo.com/v1/archive`) prioritaire, repli
documenté endpoint prévisionnel (~92 j) pour les séances récentes sans
archive ; pression + précipitations ajoutées ; décodage tolérant.
`WeatherSnapshot` : `humidity`, `windSpeedMs`, `windGustMs`,
`windFromDegrees`, `uvIndex`, `pressureHpa`,
`precipitationIntensityMmH` optionnels (jamais de zéro fictif) ;
`travelDirectionDegrees` optionnel.

Persistance : une seule requête si la séance n'a aucune observation, puis
résultat + provenance persistés avec la séance
(`PhoneAppModel.load_archived_weather`) — aucune nouvelle requête à chaque
ouverture ; cache mémoire côté détail d'activité Santé pré-import
(acteur dédié, Swift 6 strict). Priorité : observations iWorkout >
métadonnées HKWorkout (fallback à l'import) > Open-Meteo historique.
Jamais la météo actuelle pour une ancienne course.

## 9. Sommeil — deux cartes complètes

Modèles : `NightDetail` (report + segments rognés + réveils + 5 séries
nocturnes décimées à 360 pts) × 2 nuits (`nightDetail`,
`previousNightDetail`) dans `RecoveryReport`, decoder personnalisé
rétrocompatible.
Calcul : `SleepRecoveryMath.select_previous_night` (fenêtre [début−36 h,
début+2 h], épisode le plus long finissant avant la séance),
`segments_in_episode` (rognage aux bornes, aucun stade inventé),
`wake_statistics`.
Lecture : `HealthKitRecoveryReader` étendu (segments publics, T° poignet via
`appleSleepingWristTemperature` — `.interstitialTemperature` absent du SDK
27.3), `HealthKitUnits.celsius_value`.
Carte : synthèse (date, endormissement, réveil, durée totale), hypnogramme
RectangleMark 4 rangées sur vrais intervalles (légende + sélection
interactive), répartition temps/% par stade + réveils, mesures nocturnes
(FC, HRV, respiration, SpO2, T° poignet si dispo) avec min/max/moyenne,
écarts aux baselines 7/28 nuits + disclaimer (nuit suivante).

## 10. Carte du parcours — fix P0

`RoutePreview` : le tracé de base (géométrie GPS immuable) est TOUJOURS
dessiné (`MapPolyline` permanent, pleine couleur en mode Uni, gris 0,45 en
modes colorés) ; la coloration allure/FC n'est qu'une superposition sur les
segments réellement mesurés (association par horodatage aux splits). Sans
splits ou valeurs constantes : échelle nil, couleur neutre. Caméra/zoom
conservés (position initiale seule) ; retour Uni immédiat. Légende avec bornes
réelles et unités (min/km ou bpm).

Deux corrections découvertes pendant la validation captures :
- légende : les bornes d'échelle n'étaient affichées que si des splits
  existaient, donc aussi en mode Uni (bornes bpm visibles sans coloration) —
  les bornes ne s'affichent plus qu'en modes colorés ; en Uni, seule la
  mention « Tracé complet » apparaît.
- mode vérification : l'interdiction de glissement posée sur TOUTE la
  `RoutePreview` (`allowsHitTesting`) désactivait aussi le segmenté de
  coloration ; la restriction est désormais portée uniquement par la carte,
  le segmenté reste utilisable (cycle Uni→Allure→FC→Uni capturé).

## 11. Données de vérification (Debug uniquement)

`Shared/Demo/DemoSessionSeeding.swift` : 6e séance semée — course de
référence ~13 km reproduisant le cas P0 (distance système 12 500 m < fin de
série ~13 200 m), séries de course complètes, dénivelé HealthKit, FC en
dérive. Strictement isolée des builds de production (`#if DEBUG`).

## 12. Tests

- Nouveau : `Tests/iWorkoutSharedTests/SampleSeriesMathTests.swift`
  (condensés, cumul, réconciliation, cadence dérivée, décimation, nuit
  précédente, segments rognés, réveils, distance effective, altimétrie v2).
- Étendus : `HealthWorkoutImporterTests` (mapping riche, idempotence, champs
  absents nil), `ArchiveWeatherServiceTests` (archive + repli + absence de
  variables), `SchemaV2CompatTests` (champs optionnels v1),
  `DemoFixturesTests` (6 séances), `ScreensUITests` (capture des 15 cartes +
  cycle Uni→Allure→FC→Uni).
