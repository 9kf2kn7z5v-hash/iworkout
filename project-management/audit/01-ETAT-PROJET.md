# IW-00-AUDIT — 01 · État du projet

Date de l'audit : 20 décembre 2026. Niveau de preuve indiqué par section
(DIRECT_* = vérifié directement lors de cet audit ; sinon source citée).

## 1. État Git

| Élément | Valeur | Preuve |
|---|---|---|
| Branche courante | `main` | DIRECT (git) |
| Dernier commit | `ec3480d` — 16/12/2026 09:24 « TASK_STATE : consigner l'état Git » | DIRECT |
| Commit précédent | `0171082` — 16/12/2026 09:24 « État validé du 16/12 : builds iOS + watchOS OK, déploiement physique vérifié » | DIRECT |
| Distant `origin` | dépôt bare local `~/git-backups/iWorkout.git`, à jour au 09:24 du 16/12 | TASK_STATE.md (COMMENT_ONLY ici, cohérent avec l'historique) |
| Fichiers modifiés non commités | 21 fichiers (+1052 / −207 lignes) : phase F (UI étendue), backfill pré-v2, import Santé, fix crash graphiques | DIRECT (git diff --stat) |
| Fichiers non suivis | 13 : 8 sources/tests nouveaux (RunTabView, SynchronizedChartsView, SessionComparisonView, SessionAnalysisSections, LaunchArguments, DistanceSeriesResolver, FleetExtendedStats, HealthWorkoutImporter + 3 fichiers de tests), `.demo-sessions.py`, `missions/iworkout-v2-analysis/rapport-final.md` | DIRECT |
| Fichiers suivis au total | 144 | DIRECT (git ls-files) |

**Lecture** : le working tree contient un bloc de travail complet mais **non commité**
(phase F + backfill + import Santé + correctif graphique). Aucune opération Git n'a été
réalisée pendant cet audit (mission en lecture seule sur le code).

## 2. Outillage et versions

| Composant | Version | Preuve |
|---|---|---|
| macOS | 27.3 (Tahoe, build 26C60) | DIRECT (sw_vers) |
| Xcode | 27.3 (build 27C47) | DIRECT (xcodebuild -version) |
| Swift | 6.4.4 (swiftlang-6.4.4.3.6, clang-2100.5.3.3) | DIRECT |
| XcodeGen | 2.49.1 | DIRECT |
| SDK iOS / watchOS | 27.3 (iphoneos27.3, watchos27.3 + simulateurs) | DIRECT (xcodebuild -showsdks) |
| Cibles de déploiement | **iOS 17.0 / watchOS 10.0** (project.yml) | DIRECT_CONFIGURATION |
| Mode langage | Swift 6 strict (`SWIFT_VERSION: "6.0"`) | DIRECT_CONFIGURATION |
| Runtime simulateurs installés | **iOS 27.3 uniquement** — aucun runtime watchOS installé | DIRECT (simctl list runtimes) |

Xcode 27 exige macOS 26.6+ et prend en charge le debug on-device watchOS 10+
(DOCUMENTATION_APPLE : release notes Xcode 27).

## 3. Arborescence complète

```
iWorkout/
├── project.yml                     Spécification XcodeGen — source de vérité du projet
├── iWorkout.xcodeproj/             Projet généré puis patché (versionné)
│   └── project.pbxproj             (patch-watch-integration.py appliqué : embed spec 13, scheme)
├── Shared/                         Framework iWorkoutShared (cibles iOS + watchOS) — 8 606 lignes
│   ├── Compass/                    CompassService (CoreMotion), HeadingTracker (logique pure)
│   ├── Engine/                     WorkoutEngine (machine à états), WorkoutState,
│   │                               HealthKitWorkoutService, HealthKitAuthorization,
│   │                               HKSampleBatch, ConnectivityMonitor
│   ├── Export/                     SessionExporters (GPX / CSV / JSON)
│   ├── Formats/                    Formatters (virgule française explicite)
│   ├── GPS/                        GPSMath, GPSPointFilter, GPSQualityAssessor, TrackSeries
│   ├── Location/                   LocationService (CLLocationManager)
│   ├── Metrics/                    17 calculateurs purs : PaceTracker, CadenceCalculator,
│   │                               StrideAnalyzer, ZoneCalculator, TrimpCalculator, HRDriftCalculator,
│   │                               SplitCalculator, StatsAggregator, FleetStats, FleetExtendedStats,
│   │                               DistanceSeriesResolver, ElevationAnalyzer, WindRelativeMath,
│   │                               WindReportCalculator, BatteryMath, SleepRecoveryMath, RunningMath,
│   │                               SessionRecords, SessionAnalysisCalculator
│   ├── Models/                     RunningSession, AppSettings, LiveMetrics, HistoryEntry,
│   │                               SessionAnalysis, SessionSplit, WeatherSnapshot, HeartRateZones,
│   │                               GPSSample, GPSQualityReport, HealthWorkout, HealthWorkoutImporter,
│   │                               MetricSample, MetricProvenance, PauseInterval, SessionMetadata
│   ├── Store/                      SessionStore (JSON par séance, écriture atomique),
│   │                               SessionAnalysisStore, SessionSnapshotStore
│   ├── Sync/                       SyncCoordinator (WatchConnectivity), SyncMessage, SyncChunker,
│   │                               SessionConflictResolver
│   └── Weather/                    WatchWeatherService (WeatherKit), ArchiveWeatherService
│                                   (historique Open-Meteo), WeatherPresentation
├── iOS/                            App compagnon iPhone — 5 058 lignes, 20 fichiers
│   ├── iWorkoutApp.swift           Point d'entrée, composition des onglets
│   ├── ContentView.swift           TabView (Course, Historique, Statistiques, Réglages)
│   ├── PhoneAppModel.swift         Moteur observable @Observable de l'app iPhone
│   ├── RunTabView.swift             Onglet « Course » : live (métriques grandes tailles, carte,
│   │                                commandes pause/reprise/arrêt envoyées à la montre) et idle
│   ├── HistoryListView.swift       Historique + bouton « Comparer »
│   ├── SessionDetailIOSView.swift  Détail de séance (9 sections) + toolbar export/recalcul
│   ├── SessionAnalysisSections.swift  Sections Performance/Physiologie/Biomécanique/…
│   ├── SynchronizedChartsView.swift Graphiques synchronisés FC/allure/cadence/puissance
│   ├── SessionComparisonView.swift Comparaison 2 séances côte à côte
│   ├── HealthWorkoutDetailIOSView.swift Détail des activités importées Santé (non converties)
│   ├── StatsView.swift             Statistiques globales (records, charge 7/28 j)
│   ├── SettingsView.swift          Zones cardiaques, TRIMP, unités
│   ├── HealthKitReader.swift       Lecture VO2max / mesures
│   ├── HealthKitActivityReader.swift Lecture des activités HealthKit
│   ├── HealthKitRecoveryReader.swift Lecture sommeil / FC & HRV nocturnes
│   ├── HealthKitUnits.swift        Conversions d'unités HealthKit
│   ├── RecoveryService.swift       Service récupération (agrégation nuit/baselines)
│   ├── SessionAnalysisService.swift Orchestration du recalcul d'analyse
│   ├── ActivityTypePresentation.swift Libellés types d'activité
│   ├── LaunchArguments.swift       Mode démo simulateur (--demo-screen detail|stats)
│   └── Info.plist, iWorkout.entitlements (HealthKit)
├── Watch/                          App watchOS single-target — 727 lignes
│   ├── WatchApp/                   Conteneur : Info.plist (WKApplication, WKCompanionAppBundleIdentifier),
│   │                               iWorkoutWatchApp.entitlements (HealthKit)
│   ├── WatchAppExtension/          Toute l'interface : WatchApp (@main), HomeView, LiveWorkoutView,
│   │                               HistoryView, SessionDetailView, TrackMapView
│   └── WatchDonor/                 ⚠️ ORPHELIN : non référencé par le pbxproj (0 référence),
│                                   vestige d'expérimentation (marqueur legacy WKWatchKitApp)
├── Tests/iWorkoutSharedTests/      31 fichiers de tests Swift Testing — 4 048 lignes
├── scripts/
│   ├── compile-check.sh            Compilation swiftc directe multiplateforme (sans xcodebuild)
│   ├── run-host-tests.sh           Tests sur hôte macOS (module pur compilé pour macOS)
│   ├── install-watch.sh            Installation directe devicectl sur la montre physique
│   ├── deploy-devices.sh           ⚠️ OBSOLÈTE (ancien team ID, ancien bundle watch, sans post-traitement)
│   ├── patch-watch-integration.py  OBLIGATOIRE après xcodegen (pbxproj + scheme)
│   └── post-process-ios-app.py     OBLIGATOIRE après build iOS (PlugINS/ → Watch/, re-signature)
├── .demo-sessions.py               Générateur de 2 séances synthétiques v1 (fixtures simulateur)
├── missions/                       Mémoire opérationnelle (iworkout-deploy, iworkout-v2-analysis, iw-00-audit)
├── .deploy-derived/                Artefacts de build (gitignored)
├── .host-tests/                    Artefacts de tests hôte (gitignored)
└── .deploy-*.log (≈100)            Logs de build/tests (ignorés par gitignore global *.log)
```

Volume de code : **18 439 lignes de Swift** (Shared 8 606 / 60 fichiers, iOS 5 058 /
20 fichiers, Watch 727 / 6 fichiers, Tests 4 048 / 31 fichiers). DIRECT (wc -l).

## 4. Cibles, schemes et identifiants

| Cible | Type | Plateforme | Bundle ID | Produit |
|---|---|---|---|---|
| `iWorkoutShared_iOS` | framework | iOS | `fr.belmokhtar.iworkout.shared` | iWorkoutShared.framework |
| `iWorkoutShared_watchOS` | framework | watchOS | `fr.belmokhtar.iworkout.shared` | iWorkoutShared.framework |
| `iWorkout` | application | iOS | `fr.belmokhtar.iworkout` | iWorkout.app (embarque l'app watch) |
| `iWorkoutWatchApp` | application (générique) | watchOS | `fr.belmokhtar.iworkout.watchapp` | iWorkout.app (bundle watch) |
| `iWorkoutSharedTests` | bundle.unit-test | iOS | `fr.belmokhtar.iworkout.sharedtests` | — |

Schemes : `iWorkout` (iOS + framework + tests) et `iWorkout-Watch` (watch + framework).
DIRECT_CONFIGURATION (project.yml).

Choix documenté dans project.yml : la cible watch est une **application générique** sur
watchOS (le type `watchapp2` provoquait un conflit de binaire stub, `watchkit2-extension`
est retiré/désactivé en erreur dès watchOS 9.2 — cf. 05-DIAGNOSTIC-WATCH.md §7). Marqueurs
obligatoires : `WKApplication = true`, rpath `@executable_path/Frameworks`,
`SUPPORTED_PLATFORMS = "watchos watchsimulator"`.

## 5. Dépendances et frameworks

- **Aucune dépendance tierce** : 0 référence SPM dans le pbxproj, pas de Package.resolved.
  DIRECT (grep pbxproj).
- Frameworks Apple importés (comptage d'imports) : Foundation (100), SwiftUI (17), MapKit (7),
  HealthKit (7), Charts (5), CoreLocation (4), WatchConnectivity (2), Network (2),
  WeatherKit (1), WatchKit (1), Observation (1), MediaPlayer (1), CoreMotion (1),
  Testing (31, tests). DIRECT (grep).
- Services cloud utilisés : **aucun** (ni backend ni compte) ; exception :
  `ArchiveWeatherService` interroge l'API publique Open-Meteo pour la météo historique
  des séances passées (cf. 04-CATALOGUE-METRIQUES.md). DIRECT_SOURCE.

## 6. Environnement matériel observé

| Appareil | État | OS | Preuve |
|---|---|---|---|
| iPhone 16 Pro (physique, appairé) | booted, Developer Mode activé | **iOS 27.4** | DIRECT (devicectl) |
| Apple Watch Series 7 (physique, appairée) | paired, tunnel localNetwork/tcp instable (timeout observé à chaud) | **watchOS 26.6.1** | DIRECT (devicectl) |
| Simulateurs | iOS 27.3 disponible (iPhone 17, 18 Pro, …) ; **aucun runtime watchOS installé** | — | DIRECT (simctl) |

Observation clé : **aucune application tierce n'est installée sur l'iPhone actuellement**
(`devicectl device info apps` → liste vide). L'installation iPhone vérifiée le 16/12
n'est plus présente (suppression utilisateur ou autre cause — non déterminable).
DIRECT.

Identité de signature : 2 certificats « Apple Development » valides du compte personnel
gratuit (team `33UUY9****` ; l'ID affiché dans Xcode `372V****` est refusé par le build —
cf. project.yml). DIRECT (security find-identity).

## 7. Hygiène du dépôt

- `.gitignore` local : build/, DerivedData/, .deploy-derived*/, .host-tests/, xcuserdata, etc.
- Les logs `.deploy-*.log` sont exclus par le gitignore global (`*.log`). DIRECT.
- ≈ 100 logs de build/tests s'accumulent à la racine (visibles mais ignorés) : bruit de
  navigation, non bloquant.
- `Watch/WatchDonor/` : dossier orphelin non référencé (dette — cf. 07).
- `scripts/deploy-devices.sh` : obsolète, contradictoire avec l'état actuel (team ID et
  bundle ID anciens) — documenté comme tel dans les notes de mission.
- **Écart README ↔ plists (localisation)** : le README annonce « localisation
  always-and-when-in-use (tracé en arrière-plan) », mais aucune clé
  `NSLocation*UsageDescription` n'existe dans aucun Info.plist (vérifié sur les sources
  ET sur le bundle iOS compilé). `LocationService.start()` (utilisé par `WorkoutEngine`,
  côté montre) appelle `requestWhenInUseAuthorization()` : sur iOS, l'absence de la clé
  provoque un crash au moment de la demande (comportement standard Apple — INFERRED) ;
  sur watchOS, la localisation est gérée via HealthKit (workout) et héritée de l'iPhone,
  et le fonctionnement réel est confirmé sur la Series 7 (DIRECT, missions précédentes).
  Cf. 03-INVENTAIRE-FONCTIONNEL.md et 04-CATALOGUE-METRIQUES.md (GPS).
