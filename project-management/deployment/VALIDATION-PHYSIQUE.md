# IW-01-DEPLOYMENT — 05 · Validation physique

Date : 20 décembre 2026. Appareils : iPhone 16 Pro (iOS 27.4) + Apple Watch Series 7
(watchOS 26.6.1). Chaque point est étiqueté :
**VALIDÉ SUR APPAREIL** / **VALIDÉ EN SIMULATION** / **NON VÉRIFIÉ** / **BLOQUÉ**.
Les résultats d'interaction utilisateur sont consignés à réception des retours.

## 1. Installation et lancement du compagnon iPhone

| Point | Statut | Preuve |
|---|---|---|
| Build iOS signé (team personnelle) | VALIDÉ SUR APPAREIL (build) | BUILD SUCCEEDED + `codesign --verify --deep --strict` OK (TESTS-BUILDS §2/§4) |
| Installation sur l'iPhone | **VALIDÉ SUR APPAREIL** | `devicectl device install app` OK le 20/12 (~13:55) ; bundle ID présent dans `device info apps` (« iWorkout fr.***.iworkout 1.0 ») |
| Lancement sur l'iPhone | **EN ATTENTE UTILISATEUR** | Lancement CLI refusé avant re-confiance du développeur (« profile has not been explicitly trusted by the user ») — comportement connu (DIAGNOSTIC D11) ; confiance en cours par l'utilisateur (étape B.1-B.2) |

## 2. Installation et lancement de l'application Watch

| Point | Statut | Preuve |
|---|---|---|
| Build watchOS signé (arm64 + arm64_32) | VALIDÉ SUR APPAREIL (build) | BUILD SUCCEEDED + codesign OK (TESTS-BUILDS §2/§4) |
| Installation sur la montre | **VALIDÉ SUR APPAREIL** | `devicectl device install app` OK le 20/12 (~13:55), séquence base de données 1272 ; bundle ID présent dans `device info apps` |
| Lancement sur la montre | **VALIDÉ SUR APPAREIL** | « Launched application with fr.***.iworkout.watchapp bundle identifier » (devicectl, 20/12) |
| Interface visible sur la montre | EN ATTENTE UTILISATEUR | confirmation visuelle demandée (étape C.1) |

## 3. Compagnon embarqué (layout natif PlugINS/, sans post-traitement)

| Point | Statut | Preuve |
|---|---|---|
| Compagnon présent dans `PlugINS/iWorkout.app` du bundle iOS | **VALIDÉ SUR APPAREIL** (bundle installé) | vérification du bundle avant installation ; aucun dossier `Watch/` résiduel (fin de la duplication, DIAGNOSTIC D2) |
| Détection du compagnon par l'app Watch (iPhone) — test H2 | **EN ATTENTE UTILISATEUR** | étape B.3 : iWorkout doit apparaître dans la liste des apps de l'app Watch avec le layout natif |
| Installation FRAÎCHE depuis l'app Watch | **BLOQUÉ** (équipe gratuite) | profils sans plateforme watchOS (D1) ; résultat du test H1 (target natif du template) attendu |

## 4. Communication WatchConnectivity

| Point | Statut | Preuve |
|---|---|---|
| Snapshots live montre → iPhone pendant une séance | EN ATTENTE UTILISATEUR | observé via l'onglet « Course » de l'app iPhone pendant la séance de test (étape C) |
| Transfert de la séance terminée vers l'iPhone (persistance) | EN ATTENTE UTILISATEUR | historique iPhone alimenté après arrêt de la séance (étape C.4) |

## 5. HealthKit (lecture des données existantes sur iPhone)

| Point | Statut | Preuve |
|---|---|---|
| Entitlements HealthKit (apps iOS + watch) | **VALIDÉ SUR APPAREIL** (bundles) | entitlements présents dans les bundles et les profils embarqués (TESTS-BUILDS §4) |
| Import automatique des activités Santé au démarrage | EN ATTENTE UTILISATEUR | étape C.4 : historique alimenté par les activités existantes de l'app Santé |
| Lecture VO2max / mesures pour personnalisation | EN ATTENTE UTILISATEUR | observable dans le détail de séance après import |

## 6. Séance de test (démarrage, pause, reprise, arrêt)

| Point | Statut | Preuve |
|---|---|---|
| Démarrage sur la montre | EN ATTENTE UTILISATEUR | étape C.2 |
| Pause / reprise / arrêt | EN ATTENTE UTILISATEUR | étape C.2 |
| Demande d'autorisation LOCALISATION sur l'iPhone (test H3) | EN ATTENTE UTILISATEUR | clé ajoutée ce jour (C3) ; première demande réelle attendue |
| Tracé GPS / distance pendant la séance (test H3) | EN ATTENTE UTILISATEUR | métriques live (distance, allure) sur la montre et l'onglet Course iPhone |
| Persistance de la séance + transfert iPhone | EN ATTENTE UTILISATEUR | étape C.4 |

## 7. WeatherKit (statut réel)

| Point | Statut | Preuve |
|---|---|---|
| Intégration code | VALIDÉ (code) | `WatchWeatherService.fetch_current` appelé toutes les 12 min en séance |
| Entitlement `com.apple.developer.weatherkit` | **BLOQUÉ** (équipe gratuite) | erreur directe Xcode 27.3 : « Personal development teams … do not support the WeatherKit capability » (reproduite ce jour) |
| Données météo live en séance | EN ATTENTE UTILISATEUR (silence attendu) | étape C.4 : aucune donnée WeatherKit attendue ; la météo des séances passées provient de l'archive Open-Meteo |
| Résolution définitive | compte payant + entitlement (PROCEDURE-INSTALLATION §6) | 500 000 appels/mois inclus dans l'adhésion |

## 8. Captures

Dossier `captures/` : captures d'écran des appareils (`devicectl device screenshot`)
et extraits de sorties d'outillage, horodatés. (À compléter au fil des retours.)
