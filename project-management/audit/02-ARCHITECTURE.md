# IW-00-AUDIT — 02 · Architecture et responsabilités des modules

Source : lecture intégrale du code (Shared/, iOS/, Watch/), `project.yml`, plists,
scripts, missions précédentes. Niveaux de preuve : DIRECT_SOURCE sauf mention.

## 1. Vue d'ensemble

```
┌─────────────────────────── Apple Watch ───────────────────────────┐
│ WatchApp (@main)                                                  │
│  ├── RootView (TabView 2 onglets, .dark forcé)                    │
│  │    ├── HomeView      : démarrage / récupération séance         │
│  │    └── HistoryView   : 20 dernières séances                    │
│  ├── LiveWorkoutView   : live (chrono, métriques, boussole/vent,  │
│  │                       carte, pause/reprise/arrêt)              │
│  ├── SessionDetailView : détail réduit (stats, zones, carte)      │
│  └── TrackMapView      : carte polyline (non interactive)         │
│        │                                                         │
│        ▼                                                         │
│ WorkoutEngine (@MainActor, machine à états)                       │
│   ├─ HealthKitWorkoutService (HKWorkoutSession/HKLiveWorkoutBuilder)│
│   ├─ LocationService (CLLocationManager, fitness)                 │
│   ├─ CompassService (CMMotionManager, 2 Hz)                       │
│   ├─ WatchWeatherService (WeatherKit)                             │
│   ├─ ConnectivityMonitor (NWPathMonitor + WCSession)              │
│   ├─ SessionStore / SessionSnapshotStore (JSON)                   │
│   └─ SyncCoordinator (WatchConnectivity)                          │
└──────────────────────────────┬────────────────────────────────────┘
                               │ WatchConnectivity
        manifeste / fragments 500 Ko / accusés / réglages / commandes
                               │
┌──────────────────────────────▼────────────────────────────────────┐
│ iPhone (compagnon)                                                │
│  iWorkoutApp (@main) → ContentView (TabView 4 onglets)            │
│   ├── RunTabView          : live distant (~5 s) ou idle           │
│   ├── HistoryListView     : historique unifié (iWorkout + Santé)  │
│   │    ├── SessionDetailIOSView  : 9 sections + exports           │
│   │    │    ├── SynchronizedChartsView (FC/allure/cadence/puiss.) │
│   │    │    └── SessionAnalysisSections (Performance…Récupération)│
│   │    ├── HealthWorkoutDetailIOSView (activités importées)       │
│   │    └── SessionComparisonView (2 séances côte à côte)          │
│   ├── StatsView           : agrégats, records, charge 7/28 j      │
│   └── SettingsView        : zones, TRIMP, unités (source vérité)  │
│        │                                                          │
│        ▼                                                          │
│ PhoneAppModel (@MainActor @Observable)                            │
│   ├─ SyncCoordinator (même implémentation que la montre)          │
│   ├─ SessionStore (+ SessionAnalysisStore : sidecars d'analyse)   │
│   ├─ HealthKitReader / HealthKitActivityReader /                   │
│   │  HealthKitRecoveryReader (lectures VO2max, activités, nuit)   │
│   ├─ SessionAnalysisService (calcul + persistance des analyses)   │
│   ├─ RecoveryService (nuit suivante + baselines 7/28 nuits)       │
│   └─ HealthWorkoutImporter (activités Santé → séances complètes)  │
└───────────────────────────────────────────────────────────────────┘
```

## 2. Cibles et dépendances

| Cible | Rôle | Dépendances |
|---|---|---|
| `iWorkoutShared_iOS` / `_watchOS` | Framework unique, sources `Shared/` compilées 2× | Frameworks Apple uniquement |
| `iWorkout` (iOS) | Compagnon | `iWorkoutShared_iOS` (embed) + bundle watch (embed) |
| `iWorkoutWatchApp` (watchOS) | App montre single-target | `iWorkoutShared_watchOS` (embed) |
| `iWorkoutSharedTests` | Tests Swift Testing (cible iOS) | `iWorkoutShared_iOS` |

Aucune dépendance tierce (0 référence SPM). Frameworks Apple : Foundation, SwiftUI,
MapKit, HealthKit, Charts, CoreLocation, WatchConnectivity, Network, WeatherKit,
WatchKit, Observation, MediaPlayer, CoreMotion. Exception réseau : l'archive météo
historique interroge l'API publique Open-Meteo (sans clé) — seule sortie réseau de
l'app en dehors des services Apple.

## 3. Modèle de données et persistance

- **Une séance = un fichier JSON** `Application Support/iWorkout/sessions/<uuid>.json`
  (`schemaVersion 2`, champ `revision` incrémenté, décodage rétrocompatible v1).
  Écriture atomique (fichier temporaire + `replaceItemAt`). Choix documenté : pas de
  SwiftData, pour un contrôle total de l'idempotence de la synchronisation et un
  comportement identique montre/iPhone.
- **Sidecar d'analyse** `<uuid>.analysis.json` (version 2) : résultat calculé
  (splits, TRIMP, dérive, foulée, élévation, vent, qualité, récupération) ; ne modifie
  jamais la donnée brute ; invalidation par version → recalcul ; le rapport de
  récupération est préservé lors d'un recalcul.
- **Snapshot en cours** `.in-progress.json` (unique) : reprise après crash/interruption
  sur la montre.
- **Réglages** : UserDefaults côté iPhone (clé `iworkout.settings`, JSON), source de
  vérité ; poussés vers la montre à chaque modification.
- **Règle de capacité** : 20 séances max sur la montre (trim à la finalisation et à la
  récupération) ; l'iPhone conserve tout.

## 4. Machine à états de séance (WorkoutEngine)

- États : idle → running ⇄ paused → completed / interrupted / error
  (`Shared/Engine/WorkoutState.swift`, testée).
- Cadences internes : ticker 1 s (chrono + série d'allure), snapshot disque +
  publication live toutes les 5 s, météo toutes les 30 s (rafraîchie si échu, seuil
  configurable 12 min, seulement en running et si position connue), connectivité 60 s,
  médias 15 s.
- Finalisation : statistiques HealthKit définitives (`workout.statistics`), agrégats,
  trim 20, publication « ended » vers l'iPhone.
- Logique pilotable par horodatages injectés (tests).

## 5. Synchronisation Watch ↔ iPhone (WatchConnectivity)

- Protocole message (`SyncMessage`) : `manifest` (UUID + révision), `missingRequest`,
  `sessionChunk` (fragments base64 ≤ 500 000 o), `sessionAck` (après persistance),
  `settings`, `liveUpdate` (instantané ~5 s), `command` (pause/resume/stop).
- Manifeste et réglages transportés en application context.
- **Idempotence par UUID** : un fragment en double n'a aucun effet (testé).
- **Conflits** (`SessionConflictResolver`) : plus haute révision gagne ; à révision
  égale, date de fin la plus récente ; à égalité totale, la copie locale.
- ⚠️ Point de fragilité (cf. 07) : en cas d'échec de transfert, la file sortante est
  vidée sans réessai immédiat (la reprise repose sur le cycle de manifeste suivant).

## 6. Concurrence (Swift 6 strict)

- Toute la logique applicative vit sur **`@MainActor`** (moteur, modèle, services,
  lecteurs) ; les délégués système sont `nonisolated` et repassent sur l'acteur via
  `Task { @MainActor in … }`. Unicité d'entonnoir : aucune data race possible, mais
  toute la logique de séance transite par le thread principal (conception assumée,
  documentée).
- `ConnectivityMonitor` : `@unchecked Sendable` + `NSLock` (seule exception).
- Les calculateurs purs (`Shared/Metrics`, `Shared/GPS`, …) sont sans état partagé et
  massivement testés (219 tests).

## 7. Décisions structurantes (et leur justification)

| Décision | Justification documentée |
|---|---|
| Distance = cumulée HealthKit (pas le tracé GPS) | Source de vérité système ; le tracé sert la carte et le rapport de qualité ; l'écart entre les deux est mesuré et rapporté |
| JSON par séance plutôt que SwiftData | Idempotence de la synchro, comportement identique plateformes |
| Single-target watch (type `application` générique) | `watchkit2-extension` retiré (erreur dès cible ≥ 9.2) ; `watchapp2` cassé dans ce contexte (conflit stub) — cf. 05 §7 |
| Embarquement PlugINS/ au build puis déplacement Watch/ post-build | Xcode 16+ exige PlugINS/ (XcodeGen #1613) ; l'app Watch détecte le layout Watch/ — scripts obligatoires |
| Import Santé → séances iWorkout (12/16) | Cause racine du « rien n'affiche » : les activités importées de l'app Santé n'existaient pas comme séances locales |
| Backfill pré-v2 (DistanceSeriesResolver, StrideAnalyzer v2, FleetExtendedStats v2) | Séances antérieures au schéma v2 : série de distance dérivée du tracé, invalidation des sidecars < v2 |
| Aucun backend, aucune donnée cloud | Confidentialité : les données restent sur l'appareil |

## 8. Responsabilités par dossier (Shared/)

| Dossier | Responsabilité |
|---|---|
| `Models/` | Schéma des séances (v1→v2), réglings, instantanés live, zones, météo, provenance des métriques |
| `Metrics/` | 17 calculateurs purs (allure, cadence, foulée, zones, TRIMP, dérive, splits, records, flotte, élévation, vent, batterie, sommeil/récupération, qualité) |
| `GPS/` | Math haversine/région, filtre de points, qualité, séries dérivées du tracé |
| `Engine/` | Machine à états, service HealthKit workout, autorisations, connectivité |
| `Store/` | Persistance JSON (séances, sidecars, snapshot) |
| `Sync/` | Protocole WatchConnectivity, morçelage, conflits |
| `Weather/` | WeatherKit live, archive Open-Meteo, règles de présentation (vétusté) |
| `Compass/` / `Location/` | Cap lissé (logique pure testable + service CoreMotion), localisation fitness |
| `Formats/` | Formateurs partagés (virgule française explicite) |
| `Export/` | GPX / CSV / JSON |

## 9. Faiblesses structurelles identifiées (détail en 07)

- Entonnoir `@MainActor` unique pour toute la logique de séance (choix assumé).
- Réglages non restaurés au redémarrage de l'app watch (défauts appliqués — risque
  fonctionnel documenté en 03).
- Couverture de tests absente des couches système (moteur, synchro, lecteurs HealthKit)
  et de toutes les vues.
- Duplications localisées (formatters, interpolation, écriture atomique) — 07 §2.
