# IW-01-DEPLOYMENT — 04 · Tests et builds

Date : 20 décembre 2026. Toutes les exécutions citées ont eu lieu **ce jour**, sur la
configuration corrigée (commit de référence `981164f` + corrections C1–C6 de
CORRECTIONS.md). Niveaux de preuve : DIRECT (logs d'exécution conservés dans le dépôt
de travail, préfixe `.deploy-*-fresh.log`).

## 1. Tests unitaires — 219/219 verts

| Exécution | Résultat | Preuve |
|---|---|---|
| Hôte macOS (`bash scripts/run-host-tests.sh`, Swift Testing) | **219 tests / 41 suites passés** | `.deploy-host-tests-fresh.log` : « Test run with 219 tests in 41 suites passed » |
| Simulateur iOS 17 (Xcode 27.3, iPhone 17) via `xcodebuild test` | **TEST SUCCEEDED** — « Test run with 219 tests in 41 suites passed » | `.deploy-sim-tests-fresh.log` |

Aucun test désactivé ni modifié ; aucun test nouveau ajouté à cette étape (les
contrôles automatisables ajoutés sont les vérifications du script de déploiement :
signatures, layout du compagnon, expiration des profils, présence des apps après
installation — voir CORRECTIONS.md §3).

## 2. Compilations Swift 6 strict (SWIFT_VERSION 6.0)

| Build | Destination | Résultat | Preuve |
|---|---|---|---|
| App iOS + framework partagé (cible appareil) | `generic/platform=iOS` | **BUILD SUCCEEDED** | `.deploy-build-ios-fresh.log` |
| App watch + framework partagé (cible appareil) | `generic/platform=watchOS` | **BUILD SUCCEEDED** | `.deploy-build-watch-fresh.log` |
| Vérification swiftc directe (frameworks iOS 17 + watchOS 10, apps simulateurs) | `scripts/compile-check.sh` | **Compilation réussie** (4 cibles) | exécution du 20/12 13:50 |

## 3. Reproductibilité (régénération XcodeGen + DerivedData neuve)

- `rm -rf .deploy-derived-fresh` puis build complet iOS + watchOS dans cette
  DerivedData neuve : **BUILD SUCCEEDED** des deux côtés (§2).
- Pipeline script complet (`./scripts/deploy-devices.sh build`) : EXIT=0,
  signatures vérifiées, avertissements d'expiration émis correctement
  (.deploy-script-build.log).
- Aucune étape de patch post-génération : le pbxproj et le scheme générés portent
  directement l'embarquement spec 13 (`PlugINS/`) et le runnable app du scheme watch
  (vérifié par lecture des fichiers générés, DIAGNOSTIC D2/D3).

## 4. Signatures et profils (bundles du build final)

| Bundle | Vérification | Résultat |
|---|---|---|
| `iWorkout.app` (iOS) | `codesign --verify --deep --strict` | OK |
| `iWorkout.app` (watch autonome) | `codesign --verify --deep --strict` | OK |
| Frameworks embarqués (iOS + watch) | `codesign -dv` | Identité team personnelle, bundle IDs corrects (`fr.***.iworkout.shared`, `fr.***.iworkout.watchapp`) |
| Profils embarqués | décodage `embedded.mobileprovision` | Entitlements HealthKit présents ; plateformes `[iOS, xrOS, visionOS]` **sans watchOS** (D1) ; expiration **22/12/2026** (D11) |
| Info.plist watch embarqué | lecture plist | `WKApplication=true`, `WKCompanionAppBundleIdentifier`, `NSLocationWhenInUseUsageDescription`, `UIBackgroundModes=[location]` |

## 5. Contre-preuves conservées (expériences du 20/12)

| Expérience | Résultat | Preuve |
|---|---|---|
| Type `application.watchapp2` (projet éphémère, mêmes sources) | **BUILD FAILED** — « Multiple commands produce …/iWorkout.app/iWorkout » (binaire stub SDK) | log d'expérience conservé dans le dossier temporaire de travail |
| Ajout entitlement `com.apple.developer.weatherkit` (équipe gratuite) | **BUILD FAILED** — « Personal development teams … do not support the WeatherKit capability » | idem |
| Génération XcodeGen avec options natives (`copy` plugins, `run.executable`/`macroExpansion`) | pbxproj spec 13 + scheme runnable app, **sans patch** | lecture des fichiers générés (reproductible : `xcodegen generate`) |
