# Audit HealthKit — exhaustivité de la lecture des métriques (IW-UI-01-C02)

Niveau de preuve : DIRECT_SOURCE (sources relues et confirmées dans ce dépôt)
et DIRECT_IMPLEMENTATION (tests hôte exécutés). Les valeurs d'échantillonnage
sur la course 13 km réelle ne sont pas observables ici (données d'un appareil
physique) : les conditions d'absence sont documentées par le code, pas mesurées.

## 1. Chaîne de lecture

```
Autorisation (read_types) → Requête par activité (HKWorkout)
→ Mapping HealthWorkout → Import idempotent (UUID) → RunningSession persistée
→ Analyse versionnée (sidecar invalidé par currentVersion)
```

- Autorisation unique : `HealthKitAuthorization.request_access()` ; types lus
  justifiés (ceux réellement affichés ou calculés) + date de naissance
  (base des zones cardiaques). Types écrits : le HKWorkout lui-même.
- Activités : liste des HKWorkout (`workoutType`), puis par activité :
  statistiques embarquées (`allStatistics`), métadonnées, requêtes d'échantillons
  sur la fenêtre [début, fin] de l'activité, route GPS liée à l'objet.
- Import : `HealthWorkoutImporter.session(from:zones:)` — identifiant de séance
  = UUID de l'échantillon HealthKit → idempotence garantie (test hôte).
  `importerVersion = 1` ; recalcul sans doublons via `SessionAnalysis.currentVersion`
  (2 → 3) qui invalide les sidecars anciens.

## 2. Matrice par métrique

| Métrique | Type HK | Autorisation | Requête | Échantillons | Couverture | Conversions | Persisté dans | Conditions d'absence |
|---|---|---|---|---|---|---|---|---|
| Distance (total) | `distanceWalkingRunning` | oui | `allStatistics` (somme) | statistique embarquée | totale | m | `distanceMeters` | activité sans distance |
| Distance (série) | `distanceWalkingRunning` | oui | échantillons sur [début, fin] | condensés (intervalles) | fenêtre activité | m ; cumul réconcilié avec le total (tolérance ±25 % ou 50 m) | `distanceSamples` | type non fourni → vide |
| FC (courbe) | `heartRate` | oui | échantillons sur [début, fin] | condensés | fenêtre activité | count/min → bpm | `heartRateSamples` | pas de courbe → vide |
| FC (min/moy/max) | `heartRate` | oui | `allStatistics` | embarqué | totale | bpm | `min/avg/maxHeartRate` | idem |
| Énergie active | `activeEnergyBurned` | oui | `allStatistics` | embarqué | totale | kcal | `activeEnergyKcal` | idem |
| Puissance | `runningPower` | oui | échantillons sur [début, fin] | condensés | fenêtre activité | W | `powerSamples` | capteur absent → vide |
| Vitesse | `runningSpeed` | oui | idem | condensés | fenêtre activité | m/s | `runningSpeedSamples` | idem |
| Pas (série) | `stepCount` | oui | idem | condensés-compteur | fenêtre activité | count ; somme progressive en fin d'intervalle | `stepCountSamples` | idem |
| Pas (total) | `stepCount` | oui | `allStatistics` + fin de série | embarqué | totale | count | `totalSteps` | idem |
| Cadence | dérivée de `stepCount` | oui (pas) | — | — | durée active | Δpas/Δt × 60, pauses sans progression écartées | `cadenceSamples`, min/moy/max | **toujours présentée comme dérivée**, jamais comme mesure directe |
| Longueur de pas | `runningStrideLength` | oui | échantillons | condensés | fenêtre activité | m | `strideLengthSamples`, `avgStepLengthMeters` | idem |
| Contact au sol | `runningGroundContactTime` | oui | échantillons | condensés | fenêtre activité | ms (unité « ms ») | `groundContactTimeMsSamples` | idem |
| Oscillation verticale | `runningVerticalOscillation` | oui | échantillons | condensés | fenêtre activité | mm → cm (÷10) | `verticalOscillationCmSamples` | idem |
| Tracé GPS | route du HKWorkout | oui (`workoutRoute`) | `workoutRoute(predicateForObjects(from:))` puis itérateur de la route | points horodatés | route complète | lat/lon/alt/précision/vitesse | `gpsPoints` | aucune route lisible → vide |
| Dénivelé D+/D− | métadonnées `HKMetadataKeyElevationAscended/Descended` | n/a (métadonnées du workout) | `workout.metadata` | déclaratif | totale | m | `hkElevationAscendedMeters/hkDescendedMeters` | absentes → estimation GPS documentée (ElevationAnalyzer v2, `elevationSource`) |
| VO2max | `vo2Max` | oui | échantillons fenêtre élargie ±120 s, plus récent | ponctuel | fin d'effort | mL/(kg·min) | `vo2maxAtDate` | pas d'estimation → nil |
| Nom / commentaire | métadonnées `activityName` / `comments` | n/a | `workout.metadata` | déclaratif | — | texte | `name`, `comment` | clés non exposées comme constantes par le SDK 27.3 → littéraux officiels documentés ; absentes → nil |
| Météo (source) | métadonnées tierces (clés non standard) | n/a | `workout.metadata`, best-effort | déclaratif | — | T° C, humidité fraction/pourcentage, conditions | `weatherMetadata` → `weather` si aucune observation | sans température ni position → nil (jamais un zéro fictif) |
| Sommeil (stades) | `sleepAnalysis` (catégorie) | oui | segments des nuits avant/après | intervalles | nuits entières | stades rognés aux bornes de l'épisode | `NightDetail` × 2 dans `RecoveryReport` | aucun épisode significatif → message explicite |
| HRV nocturne | `heartRateVariabilitySDNN` | oui | échantillons sur la nuit | condensés | nuit | ms | série nocturne (décimée 360 pts) | idem |
| Respiration | `respiratoryRate` | oui | idem | condensés | nuit | min⁻¹ | idem | idem |
| SpO2 | `oxygenSaturation` | oui | idem | condensés | nuit | % | idem | idem |
| T° poignet | `appleSleepingWristTemperature` | oui | idem | condensés | nuit | °C (déviation) | idem | `.interstitialTemperature` n'existe pas dans le SDK 27.3 ; absent → ligne masquée |
| Date de naissance | caractéristique `dateOfBirth` | oui | `readHealthRecord` | ponctuel | — | — | réglages (zones) | refusée → zones non calculables |

## 3. Échantillons condensés et agrégés

- Lecture brute : chaque échantillon est conservé comme intervalle
  (début, fin, valeur) — `RawIntervalSample`.
- Ponctuels (début = fin) : placés à leur date.
- Chevauchements : un intervalle démarrant avant la fin du précédent est écarté
  (aucun double comptage) — test hôte.
- Compteurs d'intervalle (pas, distance) : la valeur de l'intervalle est une
  somme progressive placée en FIN d'intervalle, puis réconciliation avec le
  total déclaré (série déjà cumulée si dernière valeur ≈ total, sinon somme
  des incréments) — tests hôte.
- Cadence dérivée : Δpas/Δt entre deux pas cumulés successifs ; les pauses
  (pas constants) ne produisent aucune valeur — test hôte.

## 4. Diagnostic P0 — splits absents sur la course 13 km

Constat (reproduit par la fixture de référence `make_long_run_session` et
couvert par le test `effective_total_takes_max_of_declared_and_series`) :
la distance système déclarée (somme `distanceWalkingRunning` embarquée sur le
workout) était plus courte que la fin de la série de distance effective.
Les seuils kilométriques au-delà du total déclaré n'étaient donc jamais
franchis par le calculateur de splits → derniers kilomètres sans split.

Correction : total effectif = max(distance déclarée, fin de la série de
distance) — `DistanceSeriesResolver.effective_total_meters` — utilisé par le
calculateur de splits et par les temps standards. Le tracé GPS reste le repli
documenté lorsque la série HealthKit est absente (provenance affichée).

## 5. Comparaison app Santé / Exercice d'Apple

- Source commune : mêmes échantillons HealthKit sous-jacents ; les
  statistiques affichées par l'app Santé sont celles embarquées sur le
  HKWorkout (celles que lit aussi iWorkout via `allStatistics`).
- Divergences possibles, toutes documentées dans les cartes :
  - cadence : dérivée des pas chez iWorkout (provenance « dérivée »),
    potentiellement mesurée directement par la source ;
  - allure instantanée : dérivée de la vitesse GPS du tracé (points
    aberrants écartés) pour les séances importées ;
  - dénivelé : priorité aux métadonnées HealthKit, repli estimation GPS
    (source affichée dans la carte Altimétrie) ;
  - filtrage GPS propre à iWorkout (points rejetés comptés et affichés dans
    la carte Qualité des données).
- Séances enregistrées avant le build du 20/12 (sans données brutes v2) :
  distance dérivée du GPS, splits recalculés proprement par l'invalidation
  de version du sidecar (aucun doublon).

## 6. Limites

- Le comportement réel sur la course 13 km physique (nb d'échantillons,
  couverture par métrique) n'est pas observable dans cet environnement :
  la matrice documente ce que le code lit et les conditions d'absence, pas
  les valeurs mesurées sur l'appareil.
- Les clés météo des métadonnées sont tierces et non normalisées : lecture
  best-effort multi-clés, jamais d'invention de valeur.
