# IW-00-AUDIT — 04 · Catalogue des métriques

Pour chaque métrique : source exacte, type HealthKit, formule, unités, fréquence,
persistance, conditions de disponibilité, compatibilité Series 7, fichiers/méthodes,
tests. Base : lecture intégrale du code (DIRECT_SOURCE). Légende S7 = Series 7.

## Tableau récapitulatif

| Métrique | Source | Formule | Persistance | S7 |
|---|---|---|---|---|
| Distance | HealthKit cumulée | somme système | `distanceMeters` | ✅ |
| Allure instantanée | calcul (fenêtre 30 s, α 0.35) | lissage exponentiel | `paceSamples` | ✅ |
| Vitesse (live iPhone) | **dérivée** `3600/allure lissée` | — | non persistée (live) | ✅ |
| Vitesse max | série distance système | max Δd/Δt plafonné 15 m/s | `maxSpeedKmh` | ✅ |
| Fréquence cardiaque | HealthKit (capteur optique) | dernière valeur ~1 Hz | `heartRateSamples`, agrégats | ✅ |
| Zones cardiaques | bornes saisies (défauts génériques) | index par bornes inclusives | `zoneSeconds` + snapshot zones | ✅ |
| Cadence | **calculée** (longueur de pas + distance) | pas/min | `cadenceSamples`, agrégats | ✅ |
| Pas / foulée | calcul (Δd/longueur de pas ; repli intégration cadence) | foulée = 2 pas | `totalSteps`, `stepCountSamples` | ✅ |
| Puissance | HealthKit `runningPower` | fournie par le système | `powerSamples`, agrégats | ✅ |
| Calories | HealthKit énergie | statistiques workout finalisé | `activeEnergyKcal`, `totalEnergyKcal` | ✅ |
| Élévation / pentes | altitude GPS (pas l'altimètre) | deadband 2 m, seuils ±2 % | sidecar `elevation` | ✅ (précision GPS 5-15 m) |
| Qualité GPS | précision des points filtrés | niveaux par médiane | `gpsQuality`, `DataQualityReport` | ✅ |
| Cap boussole | CoreMotion (nord magnétique) | −yaw, lissage circulaire α 0.4 | **non persistée** | ✅ |
| Vent / météo live | WeatherKit | déplacement = provenance+180° | `weather` | ✅ |
| Météo archive (import) | API Open-Meteo | heure la plus proche | non persistée (chargée à l'ouverture) | n/a (iPhone) |
| VO2max | HealthKit **réel uniquement** | jamais d'estimation | `vo2maxAtDate` | n/a (iPhone) |
| TRIMP | calcul Banister (FC repos/max saisies) | Σ durée×HRR×A×exp(B×HRR) | sidecar `trimp` | n/a (iPhone) |
| Dérive FC / découplage | calcul (moitiés de séance) | (FC₂−FC₁)/FC₁ ; efficience v/FC ou P/FC | sidecar `drift` | n/a (iPhone) |
| Splits km/500 m/100 m | série distance (enregistrée ou dérivée GPS) | interpolation aux franchissements | sidecar splits | n/a (iPhone) |
| Temps standards / régularité | interpolation sur la série | 100 − CV des allures km | sidecar `performance` | n/a (iPhone) |
| Sommeil / récupération | HealthKit sommeil + FC + HRV SDNN | nuit suivante, baselines 7/28 nuits | sidecar `recovery` | n/a (iPhone) |
| Batteries | WKInterfaceDevice / UIDevice | delta signé | `watchBatteryStart/End` | ✅ |
| Connectivité | NWPathMonitor + WCSession | échantillons 60 s | `connectivitySamples` | ✅ |
| Médias | MPNowPlayingInfoCenter | **toujours vide en pratique** | `mediaEvents` | ⚠️ mort |

---

## Détail par métrique

### 4.1 Distance
- **Source** : distance cumulée système HealthKit `HKQuantityTypeIdentifierDistanceWalkingRunning`
  (statistique `sumQuantity`, mètres), collectée par `HKLiveWorkoutBuilder`.
  Le tracé GPS (CoreLocation filtré) alimente la carte et le rapport de qualité, **pas**
  la statistique (règle projet).
- **Filtre GPS** (`GPSPointFilter`) : précision ∈ (0, 30 m] ; intervalle ≥ 0,5 s ;
  déplacement ≤ 12 m/s × Δt × 2,0 ; coupure > 5 s comptée ; un point rejeté ne déplace
  jamais la référence. Seuils configurables (`AppSettings`).
- **Formules associées** : allure moyenne = temps actif / distance (`RunningMath.pace_sec_per_km`) ;
  longueur de tracé = somme haversine (`RunningMath.haversine_meters`).
- **Unités** : m (affichage m→km ; miles impériaux, facteur exact 0.621371192237334).
- **Fréquence** : ~1 Hz (lots HealthKit) ; positions GPS `kCLLocationAccuracyBestForNavigation`,
  `distanceFilter = 5 m`, `activityType = .fitness`, fond activé (`LocationService`).
- **Persistance** : `distanceMeters`, `gpsPoints` ([GPSSample]), `rejectedPointCount`,
  `gpsGaps`, `distanceSamples` (v2).
- **Disponibilité** : autorisation HealthKit + session workout ; tracé : autorisation
  localisation (⚠️ clé d'usage absente — cf. 03 §4.4).
- **S7** : OK (fusion GPS+inertielle système).
- **Fichiers** : `Shared/Engine/HealthKitWorkoutService.swift` (`ingest_quantity`),
  `Shared/Engine/WorkoutEngine.swift` (`update_distance`), `Shared/GPS/GPSPointFilter.swift`,
  `Shared/Location/LocationService.swift`.
- **Tests** : `RunningMathTests`, `GPSPointFilterTests`, `GPSMathTests`,
  `DistanceSeriesResolverTests`, `GPSBoundingRegionTests`.

### 4.2 Allure (instantanée lissée / moyenne)
- **Source** : série de distance système (§4.1).
- **Formule** : fenêtre glissante 30 s, distance minimale 20 m dans la fenêtre,
  lissage exponentiel α = 0.35 (`PaceTracker.add_point`, `update_smoothed_pace`) ;
  moyenne = `RunningMath.pace_sec_per_km`.
- **Unités** : s/km (affichage `M'SS"/km` ; s/mile impérial).
- **Fréquence** : mise à jour à chaque lot ; série écrite à 1 Hz (`WorkoutEngine.tick`).
- **Persistance** : `paceSamples` ; moyenne dérivée non stockée.
- **S7** : OK. **Tests** : `PaceTrackerTests` (5), `RunningMathTests`.

### 4.3 Vitesse
- **Instantanée (live iPhone)** : **dérivée** de l'allure lissée, `3600 / pace`
  (`RunTabView.current_speed_kmh`) — pas une mesure directe, non qualifiée dans l'UI.
- **Moyenne** : `RunningMath.speed_kmh(distance, seconds)`.
- **Maximale** : max des vitesses Δd/Δt de la série système, **plafonnées à 15 m/s**
  (durci, non configurable — incohérent avec les 12 m/s du filtre GPS) —
  `WorkoutEngine.update_distance` → `maxSpeedKmh`.
- **Persistance** : `maxSpeedKmh`. **S7** : OK.
- **Tests** : `RunningMathTests`, `TrackSeriesTests`, `SessionExportersTests`.

### 4.4 Fréquence cardiaque
- **Source** : HealthKit `heartRate` via le builder (capteur optique Series 7) ;
  unité `.count()` côté montre (« count = bpm », convention projet) vs `count/min`
  explicite côté iPhone (`HealthKitUnits.heart_rate_bpm`) — même convention, écriture incohérente.
- **Comportement** : dernière valeur + index de zone ; la série n'est alimentée que pendant
  `.running` (les pauses mettent à jour l'affichage seulement).
- **Agrégats** : moyenne/max (`StatsAggregator.apply_statistics`) ; min/début/fin
  (`WorkoutEngine.apply_heart_rate_extremes`).
- **Unités** : bpm. **Fréquence** : ~1 Hz.
- **Persistance** : `heartRateSamples`, `avgHeartRate`, `maxHeartRate`, `minHeartRate`,
  `startHeartRate`, `endHeartRate`.
- **S7** : OK. **Tests** : `HeartRateZoneTests`, `HRDriftTrimpTests`, `SleepRecoveryTests`.

### 4.5 Zones cardiaques
- **Bornes** : saisies utilisateur (source vérité iPhone, poussées à la montre).
  **Défauts génériques** 120/140/158/172/220 bpm.
- **Recalcul depuis l'âge Santé** : FC max estimée = 208 − 0.7×âge (< 40 ans) /
  208 − 0.9×âge (≥ 40 ans) ; bornes 60/70/80/90/100 % arrondies
  (`HeartRateZones.estimated_max_heart_rate_bpm`, `calculated_zones`) — **estimation**.
- **Index** : bornes inclusives ; sous la 1ʳᵉ → zone 1 ; au-dessus de la dernière → zone 5.
- **Temps par zone** : `ZoneCalculator.accumulate_zone_seconds` — chaque échantillon couvre
  l'intervalle suivant plafonné à 30 s (hypothèse ~1 Hz) ; intervalles invalides ignorés.
- **Persistance** : `zoneSeconds` + snapshot `heartRateZones` figé au démarrage de la séance.
  ⚠️ L'index **live** suit les réglages courants : divergence possible si modification en cours.
- **S7** : OK. **Tests** : `HeartRateZoneTests` (4), `StatsAggregatorTests`.

### 4.6 Cadence
- **Source** : **aucun type natif de cadence course** ; calcul depuis
  `HKQuantityTypeIdentifierRunningStrideLength` (mostRecent, m) + distance système.
- **Formule** : `CadenceCalculator.cadence_spm(step_length_meters, distance_delta_meters, interval_seconds)`
  — appelée dans `WorkoutEngine.update_cadence`.
- **Unités** : PAS/min. **Fréquence** : ~1 Hz.
- **Persistance** : `cadenceSamples`, `avgCadence`, `maxCadence`, `minCadence`.
- **Disponibilité** : longueur de pas fournie par le système (sinon nil, jamais estimée en live).
- **S7** : OK (`runningStrideLength` watchOS 9.2+).
- **Tests** : `CadenceCalculatorTests` (3), `StrideElevationWindBatteryTests`.

### 4.7 Foulée et pas
- **Longueur de pas** : HealthKit `runningStrideLength` ; série `strideLengthSamples`,
  moyenne `avgStepLengthMeters`.
- **Pas** : cumul Δdistance / longueur de pas pendant la séance (`update_cadence`) ;
  total `totalSteps`. **Post-séance** : `StrideAnalyzer.compute` (v2) — pas depuis la
  longueur de pas (prioritaire) **ou repli par intégration temporelle de la cadence**
  (≥ 2 échantillons), le repli est **étiqueté estimation** dans `limitations` ;
  foulées = pas / 2 ; fiabilité high/medium/none.
- **Persistance** : champs v2 + sidecar `strides`. **S7** : OK.
- **Tests** : `StrideElevationWindBatteryTests` (6).

### 4.8 Puissance de course
- **Source** : HealthKit `HKQuantityTypeIdentifierRunningPower` (watts) — fournie par le
  système (modèle interne Apple), disponible Series 7 (watchOS 9.2+).
- **Fréquence** : ~1 Hz. **Persistance** : `powerSamples`, `avgPower`, `maxPower`.
- **Usage** : tuiles live, splits (`avgPowerW`), découplage puissance/FC.
- **Tests** : indirects (`HRDriftTrimpTests`).

### 4.9 Calories
- **Source** : HealthKit `activeEnergyBurned` + `basalEnergyBurned`.
- **Comportement** : lots live = affichage seulement ; valeurs finales =
  `workout.statistics(for:)` du `HKWorkout` finalisé
  (`WorkoutEngine.apply_workout_statistics`).
- **Persistance** : `activeEnergyKcal`, `totalEnergyKcal` (nil si indisponibles).
- **Tests** : `FleetStatsTests` (« calories absentes partout : nil »).

### 4.10 Élévation et pentes
- **Source** : **altitude GPS** (`CLLocation.altitude`) — l'altimètre barométrique de la
  Series 7 est présent mais **non utilisé**.
- **Formules** : `ElevationAnalyzer.compute` — dénivelé +/- avec deadband 2 m à référence
  glissante ; segments : pente > +2 % montée, < −2 % descente ; profil décimé ;
  `limitations` documente « précision verticale typique 5-15 m ».
  **Allure ajustée à la pente** (`TrackSeries.grade_adjusted_pace_sec_per_km`) :
  facteur 1 − 4 × pente, pente clampée ±20 % — **modèle non homologué**.
- **Persistance** : sidecar `elevation` ; dénivelés par split.
- **Tests** : `StrideElevationWindBatteryTests` (5), `TrackSeriesTests`.

### 4.11 Qualité GPS
- **Mesure** : `GPSQualityAssessor.assess(points, rejectedCount, gaps)` ; niveaux par
  **médiane de précision** : ≤ 10 m excellente ; ≤ 20 m bonne (si coupure max < 30 s) ;
  ≤ 30 m moyenne ; sinon faible.
- **Live** : précision du dernier point accepté (vert ≤ 10 / jaune ≤ 20 / rouge > 20).
- **Persistance** : `gpsQuality` (+ `DataQualityReport` : rejetés, coupures, écart
  distance système/tracé). **Tests** : `GPSQualityAssessorTests` (5).

### 4.12 Cap boussole
- **Source** : `CMMotionManager.deviceMotion`, référentiel nord magnétique
  (`.xMagneticNorthZVertical`), 2 Hz — `CompassService`.
- **Formule** : cap horaire = −yaw normalisé [0, 360) ; lissage circulaire exponentiel
  α = 0.4 ; fiable si mesure < 3 s et dispersion circulaire < 45° sur 6 s
  (`HeadingTracker.feed`, `reading(now:)`).
- **Persistance** : **non persistée** (le vent post-séance utilise le cap du tracé GPS).
- **S7** : OK. **Tests** : `HeadingTrackerTests` (6).

### 4.13 Vent
- **Source** : observation WeatherKit (vitesse m/s, rafales, direction de **provenance** °).
- **Présentation** : direction de **déplacement** = provenance + 180°
  (`RunningMath.travel_direction`) ; cardinaux ; km/h (`WindMath.kmh(from_ms:)`).
- **Post-séance** : `WindReportCalculator.compute(weather, gpsPoints)` — composantes
  longitudinale/latérale (`WindRelativeMath.relative_wind`, > 0 favorable), cap du
  coureur issu du tracé GPS.
- **Persistance** : `weather` + sidecar `wind`. **Tests** : `RunningMathTests`,
  `StrideElevationWindBatteryTests`.

### 4.14 Météo live
- **Source** : WeatherKit `.current` + `.hourly` (`WatchWeatherService.fetch_current`).
- **Champs** : température °C, ressentie, humidité 0–1, vent/rafales m/s, provenance °,
  condition (code + SF Symbol), UV, pression hPa, précipitations mm/h.
- **Cadence** : boucle 30 s vérifiant l'échéance (12 min, configurable), seulement en
  `.running` et si position connue.
- **Fraîcheur** : `WeatherPresentation.maxFreshAgeSeconds = 15 min` — « maintenant »
  sinon « il y a N min » (jamais présenté comme actuel au-delà).
- **Persistance** : `weather: [WeatherSnapshot]`. **Tests** : `WeatherPresentationTests` (5).

### 4.15 Météo historique (archive) — activités importées
- **Source** : API publique **Open-Meteo** (sans clé) — `ArchiveWeatherService`
  (endpoint forecast, hourly, UTC, jour ± 1 ; couverture ~92 jours).
- **⚠️ Valeurs par défaut masquées** : humidité ?? **0**, vent ?? **0**, rafales ?? **0**,
  direction ?? **0°** (= nord), code WMO ?? **3** (nuageux) ; UV/pression/précipitations
  **nil**. Des zéros physiquement invraisemblables peuvent s'afficher comme observations.
  **Risque moyen — le plus élevé du catalogue.**
- **Tests** : `ArchiveWeatherServiceTests` (5).

### 4.16 VO2max
- **Source** : HealthKit `vo2Max` (mL/(kg·min)) — **mesure réelle uniquement,
  jamais d'estimation** ; « Non disponible » sinon.
- **Formules** : `HealthKitReader.fetch_latest_vo2max`, `fetch_vo2max(on:)` (dernière
  mesure ≤ date), `fetch_vo2max_sample(on:)`.
- **Persistance** : `vo2maxAtDate` {valeur, date de mesure, source} ; backfill des 10
  séances récentes sans valeur.
- **Tests** : `HealthWorkoutImporterTests`.

### 4.17 TRIMP (charge d'entraînement)
- **Formule** (Banister, `TrimpCalculator.banister_contribution`) :
  TRIMP_i = durée_min × HRR × A × exp(B × HRR) ; A/B = 0.64/1.92 (homme), 0.60/1.67 (femme) ;
  HRR = (FC − repos)/(max − repos) clampé à 1.5.
- **Contraintes** : plage 40–230 bpm (hors bornes rejetées), intervalle ≤ 60 s,
  ≥ 30 intervalles valides sinon nil.
- **Paramètres** : FC repos (défaut **60**), FC max (défaut **190**), sexe (défaut male)
  — **défauts appliqués sans signal si non configurés (risque moyen)**.
- **Sorties** : total, /min, /km, par zone, fiabilité ; flotte : TRIMP 7/28 j,
  ratio aigu/chronique = (TRIMP7/7)/(TRIMP28/28) (« indicateur, non diagnostique »).
- **Tests** : `HRDriftTrimpTests` (9), `FleetExtendedStatsTests`.

### 4.18 Dérive FC / découplage cardio-respiratoire
- **Formules** (`HRDriftCalculator.compute`) : dérive = (FC₂ᵩ − FC₁ᵨ)/FC₁ᵨ × 100 ;
  découplage = (efficience₁ − efficience₂)/efficience₁ × 100, efficience = vitesse/FC
  **ou puissance/FC** (puissance privilégiée si disponible).
- **Conditions** : durée active ≥ 20 min ; couverture FC sur chaque moitié (sinon nil).
- **Persistance** : sidecar `drift`. **Tests** : `HRDriftTrimpTests` (5).

### 4.19 Splits
- **Calcul** (`SplitCalculator`) : franchissements de seuils (km / 500 m / 100 m / blocs
  actifs) par **interpolation linéaire** sur la série de distance ; temps actif exclut
  les pauses ; splits 100 m refusés si < 20 échantillons/km.
- **Base** : série `distanceSamples` enregistrée, sinon **dérivée du tracé GPS**
  (`DistanceSeriesResolver.resolve` : provenance `recorded`/`derived`/`none`) — les
  séances pré-v2 sont couvertes, avec note affichée.
- **Champs par split** : allure, vitesse, FC moy/min/max, cadence, pas interpolés,
  longueur de pas, puissance, dénivelé +/-, fiabilité.
- **Persistance** : sidecar splits + `distanceSeriesSource`.
- **Tests** : `SplitCalculatorTests` (10), `DistanceSeriesResolverTests` (7).

### 4.20 Temps standards, meilleur/lent km, régularité
- **Temps standards** : cibles [400, 800, 1000, 5000, 10000, 21097.5] m ;
  `seconds_to_reach` par interpolation (`SessionRecords.standard_times`) —
  « non homologués » (affiché).
- **Meilleur/pire km** : depuis les splits km. **Régularité** : 100 − CV (écart-type/
  moyenne × 100 des allures km), bornée [0,100], nil si < 2 km — **échelle arbitraire**.
- **⚠️ Double définition de « meilleur km »** : ici (splits) vs `TrackSeries.best_kilometer_pace_sec_per_km`
  (allure lissée sur 1 km complet du tracé) — risque de confusion.
- **Tests** : `SessionRecordsTests` (8), `TrackSeriesTests` (10).

### 4.21 Sommeil et récupération
- **Sources** : HealthKit `sleepAnalysis`, `heartRate`, `heartRateVariabilitySDNN`,
  `respiratoryRate`, `oxygenSaturation` (`HealthKitRecoveryReader`).
- **Sélection de la nuit** : fenêtre [fin − 2 h, fin + 36 h], épisode ≥ 3 h, le plus long
  démarrant après la séance (`SleepRecoveryMath.select_night`) ; segments fusionnés si
  trou ≤ 60 s ; stades mappés vers noms canoniques **français** (fragilité : matching par
  chaînes exactes).
- **NuitReport** : durée, secondes/stade, FC nocturne moyenne **pondérée par le temps**
  (trous plafonnés 10 min), HRV SDNN moyen (jamais converti en RMSSD), respiration, SpO2.
- **Baselines** : nuits strictement avant la séance ; 7 j (min 3 nuits) et 28 j (min 10
  nuits) ; écart relatif %. Fenêtre fermée = now ≥ fin + 36 h.
- **Cadre affiché** : « TENDANCES … jamais un diagnostic ».
- **Persistance** : sidecar `recovery`. **Tests** : `SleepRecoveryTests` (17).

### 4.22 Batteries
- **Montre** : `WKInterfaceDevice` (monitoring activé au démarrage de séance) ;
  `watchBatteryStart/End` ; consommation `BatteryMath.report` (delta %, %/h ; delta
  négatif possible si charge).
- **iPhone** : live uniquement (`UIDevice.batteryLevel`) — **non persistée**.
- **Tests** : `StrideElevationWindBatteryTests` (4).

### 4.23 Connectivité
- **Sources** : `NWPathMonitor` (`ConnectivityMonitor`) + `WCSession.isReachable`.
- **Échantillonnage** : 60 s : wifi/cellulaire/internet/lien Watch–iPhone + description.
- **Persistance** : `connectivitySamples`. **Tests** : aucun direct (couche système).

### 4.24 Appareil / application
- `make_device_info` : modèle watch, version watchOS, version app, `gpsSource = "watch"` ;
  `externalSensorsDetected` = false constant ; `phoneModel/phoneOSVersion` = nil permanent.
- **Persistance** : `deviceInfo`, `appVersion`.

### 4.25 Médias
- `MPNowPlayingInfoCenter` pollé toutes les 15 s ; signature titre|artiste ; nature
  déduite des bits `MPMediaType` ; `playState` toujours « observed ».
- **Réalité** : le centre ne reflète que ce que l'app pose ; iWorkout n'en pose jamais →
  événements **toujours vides** (fonction morte — cf. 03 W13).

### 4.26 Durée / temps actif / pauses
- `totalDuration` (horloge), `activeDuration` (segments accumulés), `pauses: [PauseInterval]`.
- Chrono 1 Hz ; les pauses suspendent collecte location/boussole/HealthKit.
- **Tests** : `RunningMathTests`, `WorkoutStateMachineTests`.

### 4.27 Statistiques de flotte
- `FleetStats.compute` : sommes, allure globale, plus longue séance, FC moyenne.
- `FleetExtendedStats.compute(sessions, settings, now)` : records (meilleur temps standard,
  plus longue durée, vitesse moyenne max), fenêtres 7/28 j, TRIMP, ratio aigu/chronique,
  semaines actives sur 8 semaines glissantes.
- ⚠️ Incohérence pré-v2 : `FleetRecords` sans repli dérivé GPS vs `FleetExtendedStats`
  avec `DistanceSeriesResolver` (cf. 03 §4.7).
- **Tests** : `FleetStatsTests` (5), `FleetExtendedStatsTests` (7), `SessionRecordsTests`.

### 4.28 Traçabilité et qualité
- `SessionAnalysisCalculator.compute` assemble tous les rapports ; `DataQualityReport`
  par métrique : source, échantillons, couverture, fiabilité, note.
- `MetricProvenance` : `MetricSource` (measured/healthKit/weatherKit/coreLocation/
  calculated/**estimated**/unavailable), `MetricReliability`, `formulaVersion`,
  `limitations` affichée tel quel. **Atout fort de l'auditabilité.**

## 5. Compatibilité Apple Watch Series 7 (synthèse)

| Capacité | Series 7 | Usage iWorkout |
|---|---|---|
| GPS fréquence simple | ✅ | tracé filtré + distance système |
| Cardio optique | ✅ | FC live + séries |
| Puissance course (`runningPower`) | ✅ (watchOS 9.2+) | tuiles, splits, découplage |
| Longueur de pas (`runningStrideLength`) | ✅ (watchOS 9.2+) | cadence, pas, foulée |
| Altimètre barométrique | ✅ présent | **non utilisé** (altitude GPS) |
| Boussole magnétique | ✅ | cap 2 Hz lissé |
| Batterie (WKInterfaceDevice) | ✅ | début/fin + live |
| WeatherKit / HealthKit workout / WatchConnectivity / Network | ✅ | météo, collecte, synchro, connectivité |

Aucune API postérieure à watchOS 10 n'est utilisée (aucune annotation `@available` ;
contrôle statique Swift 6 strict avec cible 10.0).

## 6. Valeurs estimées, simulées, arbitraires ou potentiellement trompeuses

| # | Valeur | Où | Présentation | Risque |
|---|---|---|---|---|
| 1 | Zones par défaut 120/140/158/172/220 + **non-restauration sur la montre** | `HeartRateZones.defaults`, `WatchApp` | sans avertissement | **Moyen-élevé** (temps par zone, TRIMP/zone faux possibles) |
| 2 | Météo archive : zéros par défaut (humidité 0 %, vent 0, direction 0°) + code 3 | `ArchiveWeatherService.make_snapshot` | comme observations | **Moyen** |
| 3 | TRIMP avec paramètres par défaut (repos 60 / max 190 / male) | `AppSettings` | sans signal | Moyen |
| 4 | Allure ajustée à la pente (1 − 4×pente, clamp ±20 %) | `TrackSeries` | « plat équivalent » | Moyen (modèle non homologué) |
| 5 | Régularité 100 − CV | `SessionRecords` | score 0–100 sans norme | Moyen |
| 6 | Vitesse live = 3600/allure lissée (dérivée, non qualifiée en UI) | `RunTabView` | cellule « Vitesse » | Faible-moyen |
| 7 | Cadence/pas dérivés (présentés comme mesures) | `CadenceCalculator`, `update_cadence` | tuiles/détails | Faible (dérivation documentée en code) |
| 8 | « Meilleur rythme fiable » = pic d'allure lissée (pas une allure sur distance) | `RunningSession.bestPaceSecPerKm` | libellé « fiable » | Faible-moyen |
| 9 | Vitesse max plafonnée silencieusement à 15 m/s | `WorkoutEngine.update_distance` | record | Faible |
| 10 | Pas : repli par intégration de cadence **étiqueté estimation** | `StrideAnalyzer` | `limitations` affichée | Faible (bien signalé) |
| 11 | Stades de sommeil matchés par chaînes françaises exactes | `sleep_stage_name` | sections récupération | Faible (fragilité interne) |
| 12 | Données de démonstration | `.demo-sessions.py` (fixtures synthétiques) | simulateur uniquement | Nul (hors production) |

**Conclusion** : aucune valeur n'est inventée de toutes pièces (nil systématique quand la
donnée manque, provenance + `formulaVersion` + `limitations` sur chaque rapport,
disclaimers « jamais un diagnostic »). Les risques principaux : (a) paramètres par défaut
appliqués sans signal (zones, TRIMP), (b) dérivations non qualifiées dans l'UI,
(c) zéros de la météo archive, (d) double définition du « meilleur km ».
