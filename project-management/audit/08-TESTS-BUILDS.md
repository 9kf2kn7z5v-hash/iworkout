# IW-00-AUDIT — 08 · Tests et compilations

Tous les résultats ci-dessous sont **DIRECT** : exécutés pendant cet audit le
20/12/2026, logs conservés dans le répertoire temporaire de session
(`/private/var/folders/…/opencode/iw00-*.log`). Aucune modification de code n'a
été effectuée entre les exécutions.

## 1. Environnement

| Élément | Valeur |
|---|---|
| macOS / Xcode | macOS 27.3 / Xcode 27.3 (27C47) |
| Swift | 6.4.4 (mode strict) |
| SDK | iOS 27.3, watchOS 27.3 |
| Simulateur | iPhone 17, iOS 27.3 (seul runtime installé — aucun runtime watchOS) |
| Cibles de déploiement | iOS 17 / watchOS 10 (project.yml) |

## 2. Exécutions de l'audit (4)

### 2.1 Tests sur hôte macOS — `./scripts/run-host-tests.sh`

- **Résultat : RÉUSSI** (`EXIT_HOST_TESTS=0`).
- « Test run with **219 tests in 41 suites passed** » (Swift Testing).
- Log : `iw00-host-tests.log`.

### 2.2 Compilation croisée — `./scripts/compile-check.sh`

- **Résultat : RÉUSSI** (`EXIT_COMPILE=0`) — « ✓ Compilation réussie : framework
  iOS + watchOS, app iOS, extension watchOS ».
- Avertisseurs : voir §3 (5 distincts).
- Log : `iw00-compile-check.log`.

### 2.3 Tests sur simulateur iOS — `xcodebuild test`

- Commande : `xcodebuild -project iWorkout.xcodeproj -scheme iWorkout
  -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 17'
  -derivedDataPath .deploy-derived test`.
- **Résultat : `** TEST SUCCEEDED **`** — « Test run with **219 tests in 41
  suites passed** ». Le compteur XCTest affiche « Executed 0 tests » : toute la
  suite est en Swift Testing (mécanisme séparé), ce qui est normal.
- Observation d'environnement : `xcodebuild test` **n'a pas réinstallé l'app**
  sur le simulateur ; l'installation explicite (`simctl install`) a été faite
  pour les captures (cf. 06 §1).
- Log : `iw00-sim-tests.log`.

### 2.4 Build watchOS générique — `xcodebuild build`

- Commande : `xcodebuild -project iWorkout.xcodeproj -scheme "iWorkout-Watch"
  -configuration Debug -destination "generic/platform=watchOS"
  -derivedDataPath .deploy-derived -allowProvisioningUpdates build`.
- **Résultat : `** BUILD SUCCEEDED **`** (13:22, arbre courant du jour).
- Produit : `.deploy-derived/Build/Products/Debug-watchos/iWorkout.app`,
  binaire universel arm64 + arm64_32 (vérifié `codesign -dv` — cf. 05 §2).
- Seul avertisseur : extraction de métadonnées AppIntents ignorée (bénin).
- Log : `iw00-watch-build.log`.

## 3. Avertisseurs de compilation mesurés (DIRECT)

| # | Warning | Localisation | Exécution(s) |
|---|---|---|---|
| W1 | `result of call to 'replaceItemAt(_:withItemAt:backupItemName:options:)' is unused [#NoUsage]` | `Shared/Store/SessionStore.swift:31` | compile-check (×2 plateformes) |
| W2 | idem | `Shared/Store/SessionSnapshotStore.swift:24` | idem |
| W3 | idem | `Shared/Store/SessionAnalysisStore.swift:30` | idem |
| W4 | `'source' was deprecated in iOS 9.0 [#DeprecatedDeclaration]` | `iOS/HealthKitRecoveryReader.swift:116` (`sample.source.name`) | compile-check |
| W5 | `no calls to throwing functions occur within 'try' expression [#UnnecessaryEffectMarker]` | `Shared/Engine/HealthKitWorkoutService.swift:43` | compile-check |
| W6 | `initialization of immutable value 'speed' was never used [#NoUsage]` | `Tests/iWorkoutSharedTests/PaceTrackerTests.swift:56` | xcodebuild simulateur |
| W7 | `Metadata extraction skipped, no AppIntents.framework dependency found` | système (appintentsmetadataprocessor) | tous builds — bénin |

W1–W3 : l'écriture atomique ignore le résultat de `replaceItemAt` (l'échec
n'est pas signalé — à traiter avec un `try` ou `_ =` explicite). Aucun warning
de concurrence, aucune erreur, sur aucune des 4 exécutions.

## 4. Builds antérieurs (mission de déploiement 15-16/12 — lecture de logs)

- ≈ 10 logs de build à la racine (`.deploy-*.log`, ignorés par git) : builds
  iOS/watchOS itérés pendant le diagnostic d'installation.
- Deux avertisseurs récurrents sur la cible iOS (absents des exécutions ci-dessus
  car non bloquants) :
  - `All interface orientations must be supported unless the app requires full screen`
    (pas de `UISupportedInterfaceOrientations` dans l'Info.plist) ;
  - `A launch configuration or launch storyboard or xib must be provided…`
    (pas d'écran de lancement déclaré — `UILaunchScreen`).
- Le bundle iOS du 16/12 contient deux emplacements du contenu watch
  (`PlugINS/` et `Watch/`) — résidus de builds successifs sans nettoyage
  (cf. 05 §4, 07 §5 H6).

## 5. Portée des tests (rappel — détail en 07 §6)

- **219 tests Swift Testing, 31 fichiers, 41 suites** : logique pure
  (calculateurs, GPS, synchro pure, stores, sérialisation, exports, machine à
  états). Tous verts sur hôte et sur simulateur.
- **Non couvert** : `WorkoutEngine` (1 035 lignes), `SyncCoordinator`,
  `HealthKitWorkoutService`, lecteurs HealthKit iPhone, `PhoneAppModel`,
  toutes les vues. Aucun test UI ni test d'intégration WatchConnectivity/HealthKit
  réel (nécessiterait appareil physique).
- Les composants de la phase non commitée (`HealthWorkoutImporter`,
  `FleetExtendedStats`, `DistanceSeriesResolver`) ont chacun leur fichier de
  test — inclus dans les 219.

## 6. Conclusion

- L'arbre courant **compile sans erreur** sur les 4 configurations vérifiées
  (framework iOS, framework watchOS, app iOS, app watchOS) et **passe l'intégralité
  de sa suite de tests** (219/219) sur hôte macOS et sur simulateur iOS.
- La dette d'avertisseurs est faible (6 distincts, aucun bloquant) ; les plus
  notables : résultat ignoré de `replaceItemAt` (W1–W3) et API `source`
  dépréciée (W4).
- Le build watchOS est fonctionnel côté compilation ; le blocage d'installation
  sur la Series 7 est un problème de **provisioning**, pas de build (cf. 05).
