# IW-00-AUDIT — 07 · Qualité technique

Base : lecture intégrale + greps de référence sur tout le repo (DIRECT_SOURCE) ;
warnings mesurés pendant cet audit (DIRECT) et dans les 10 derniers logs de build.

## 1. Code mort (vérifié par comptage de références)

| Élément | Emplacement | Statut |
|---|---|---|
| `zone_name(for_bpm:)` | `Shared/Models/HeartRateZones.swift:83` | Jamais appelé (l'UI formate elle-même) |
| `pausedDuration` | `Shared/Models/RunningSession.swift:238` | Propriété calculée sans référence |
| `pending_snapshot` | `Shared/Engine/WorkoutEngine.swift:284` | Propriété publique sans appelant (`hasPendingSnapshot` est utilisé) |
| `delete_analysis(for:)` | `iOS/SessionAnalysisService.swift:54` | Méthode publique sans appelant |
| `Watch/WatchDonor/` | dossier entier | Orphelin, non référencé par `project.yml` ni pbxproj (vestige d'expérimentation) |
| `scripts/deploy-devices.sh` | script entier | **Obsolète** : team ID ancien refusé, bundle watch ancien (`…watchkit-extension`), sans post-traitement |
| Champs schéma v2 | `name`, `comment`, `intent`, `phoneBatteryStart/End`, `phoneModel/OSVersion`, `externalSensorsDetected` | Persistés mais jamais remplis (cf. 03 §4) |
| Section médias | `WorkoutEngine.poll_media` + `MediaSection` | Câblée mais inerte (événements toujours vides) |

Faux positifs écartés : délégués système (CLLocationManager, HKWorkoutSession, WCSession)
appelés par le framework, pas par le code source.

## 2. Duplications

| # | Duplication | Emplacements |
|---|---|---|
| D1 | `degrees_to_radians` (formule identique) | `RunningMath.swift:86` ↔ `WindRelativeMath.swift:114` |
| D2 | Interpolation linéaire de série cumulative (corps identiques ×3) | `SplitCalculator.value_at_time` ↔ `HRDriftCalculator.value_at` ↔ `SynchronizedChartsView.KMLookup.km(at:)` |
| D3 | Sanitisation de série de distance (différence sémantique subtile sur plateau) | `SplitCalculator.swift:199` ↔ `SessionRecords.swift:131` |
| D4 | Boucle haversine cumulée (5 implémentations) | `GPSMath.track_length_meters`, `TrackSeries` (4×), `SynchronizedChartsView.prepare_elevation` ; + recalcul local du dénivelé dans `HealthWorkoutDetailIOSView` au lieu de réutiliser `ElevationAnalyzer` |
| D5 | Écriture atomique tmp + `replaceItemAt` (3 copies) | `SessionStore.save`, `SessionSnapshotStore.save`, `SessionAnalysisStore.save` |
| D6 | Chemin `Application Support/iWorkout/sessions` reconstruit 3× | les 3 stores |
| D7 | Plus longue distance/durée calculée dans deux calculateurs coexistants | `FleetStats` ↔ `FleetExtendedStats` |
| D8 | Formatters locaux dupliqués dans les vues iOS | `bpm_string` ×4, `kcal_string` ×4, `distance_string` ×4, `spm_string`/`speed_string` |
| D9 | `DateFormatter` fr_FR « d MMM yyyy · HH:mm » ×4 (+ variantes ×7) | HistoryListView, SessionDetailIOSView, SessionComparisonView, HealthWorkoutDetailIOSView, RunTabView, SessionAnalysisSections, SynchronizedChartsView |
| D10 | Trois lecteurs HealthKit de structure similaire + constante `vo2max_unit` dupliquée | `HealthKitReader`, `HealthKitActivityReader`, `HealthKitRecoveryReader`, `HealthKitUnits` |

## 3. Concurrence (Swift 6 strict)

- **Entonnoir `@MainActor` unique** pour toute la logique de séance (moteur, modèle,
  services, lecteurs) ; délégués `nonisolated` → `Task { @MainActor in … }`. Sûreté
  statiquement garantie (builds verts), au prix d'un thread principal saturable.
- `ConnectivityMonitor` : `@unchecked Sendable` + `NSLock` (seule exception — à préserver).
- **Polling fragile** : `HealthKitWorkoutService.wait_for_stopped` attend un flag posé
  par un délégué via `Task.sleep(100 ms)` jusqu'à 10 s (un mécanisme de continuation
  serait plus robuste).
- **Perte de données potentielle** : `SyncCoordinator.didFailToTransferUserInfo` vide
  toute la file sortante sans réessai (reprise via le cycle de manifeste suivant seulement).
- Aucun data race détectable ; aucun TODO/FIXME/HACK/XXX dans le code (grep : 0).

## 4. Avertisseurs de compilation

### Mesurés pendant cet audit (DIRECT)

| Warning | Localisation | Source |
|---|---|---|
| `result of call to 'replaceItemAt…' is unused [#NoUsage]` | `SessionStore.swift:31`, `SessionSnapshotStore.swift:24`, `SessionAnalysisStore.swift:30` | compile-check.sh (×2 plateformes) |
| `'source' was deprecated in iOS 9.0` | `iOS/HealthKitRecoveryReader.swift:116` (`sample.source.name`) | compile-check.sh |
| `no calls to throwing functions occur within 'try' expression` | `Shared/Engine/HealthKitWorkoutService.swift:43` | compile-check.sh |
| `initialization of immutable value 'speed' was never used` | `Tests/iWorkoutSharedTests/PaceTrackerTests.swift:56` | xcodebuild simulateur (localisé ce jour) |
| `Metadata extraction skipped, no AppIntents.framework dependency found` | build system | bénin (pas d'AppIntents) |

### Dans les 10 derniers logs de build (16/12)
- Les 3 `#NoUsage` ci-dessus (9 occurrences sur 10 logs).
- `All interface orientations must be supported unless the app requires full screen`
  (cible `iWorkout`) : absence de `UISupportedInterfaceOrientations` dans Info.plist.
- `A launch configuration or launch storyboard or xib must be provided…` : absence de
  `UILaunchScreen` (aucun écran de lancement déclaré).

## 5. Configuration et hygiène

| # | Constat | Gravité |
|---|---|---|
| H1 | **Aucune clé `NSLocation*UsageDescription`** alors que `LocationService` demande l'autorisation (README revendique « always-and-when-in-use ») — crash standard iOS si la demande est effectivement déclenchée côté iPhone ; cf. 03 §4.4 | **Haute** |
| H2 | Identifiants codés en dur : UDID montre dans `install-watch.sh`, team ID obsolète dans `deploy-devices.sh`, UDID iPhone dans TASK_STATE | Faible (portabilité) |
| H3 | Scripts dépendants de la machine : chemins absolus `/Applications/Xcode.app` + SDK CommandLineTools, arm64 uniquement | Faible |
| H4 | Patches regex sur artefacts générés (`patch-watch-integration.py` sur pbxproj + scheme) — fragiles face à un changement de format XcodeGen (documenté dans le script, idempotent, échecs explicites) | Moyen |
| H5 | ≈ 100 logs `.deploy-*.log` à la racine (ignorés par gitignore global) : bruit de navigation | Faible |
| H6 | Bundle iOS du 16/12 contenant à la fois `PlugINS/iWorkout.app` et `Watch/iWorkout.app` (résidus de builds successifs) | Faible |
| H7 | `TARGETED_DEVICE_FAMILY: "1,2"` (iPad) sans adaptation vérifiée | Faible |
| H8 | `.demo-sessions.py` caché à la racine (fixture utile mais invisible) | Faible |
| H9 | Écart doc/implémentation : cadence live watch revendiquée (README), absente de l'UI | Faible |

## 6. Cartographie des tests et trous de couverture

**Suite** : Swift Testing, 31 fichiers, 219 `@Test`, 4 048 lignes. Exécution hôte macOS
et simulateur iOS. **Aucun test UI**, aucun test d'intégration WatchConnectivity/HealthKit réel.

### Couverture par zone
- **Excellente (logique pure)** : tous les calculateurs `Shared/Metrics` (sauf
  `SessionAnalysisCalculator` — orchestrateur, couvert incidemment — et
  `WindReportCalculator`), `Shared/GPS` complet, `Formats`, `Store.SessionStore` (+trim),
  protocole sync pur (`SyncMessage`, `SyncChunker`, `SessionConflictResolver`),
  machine à états `WorkoutState`, boussole pure `HeadingTracker`, météo présentation +
  archive, exports, sérialisation/schéma v1→v2, import Santé, historique unifié.
- **Sans test (couches système — choix assumé, protection = compilation stricte)** :
  `WorkoutEngine` (1 035 lignes, le plus gros fichier du projet),
  `HealthKitWorkoutService`, `HealthKitAuthorization`, `HKSampleBatch`,
  `ConnectivityMonitor`, `SyncCoordinator` (318 lignes), `WatchWeatherService`,
  `LocationService`, `CompassService`, `SessionSnapshotStore`, `SessionAnalysisStore`.
- **Sans test (côté iPhone, trou le plus significatif au regard du travail non commité)** :
  `PhoneAppModel` (flux `start_sync`, import, réglages), toutes les vues, les 3 lecteurs
  HealthKit, `RecoveryService`, `SessionAnalysisService`.
- Les nouveaux composants non commités (`HealthWorkoutImporter`, `FleetExtendedStats`,
  `DistanceSeriesResolver`) ont chacun leur fichier de test — bonne pratique respectée.

## 7. Synthèse qualité

- **Points forts** : zéro dépendance tierce, Swift 6 strict sans violation, zéro
  TODO/FIXME, traçabilité des métriques (provenance, `formulaVersion`, `limitations`),
  tests exhaustifs de la logique pure, documentation en code dense et justifiée.
- **Priorités de remédiation suggérées** (sans exécution — audit seul) :
  1. Clés de localisation manquantes (H1) — risque de crash sur iOS.
  2. Restauration des réglages au démarrage de l'app watch (03 §4.1) — risque fonctionnel.
  3. Padding inférieur des listes face à la tab bar flottante (U1).
  4. Facteurs de duplication D2/D4/D5/D8/D9 (maintenabilité).
  5. Retrait du code mort et des artefacts obsolètes (WatchDonor, deploy-devices.sh).
  6. Tests du flux `PhoneAppModel.start_sync` (chemin critique non commité).
