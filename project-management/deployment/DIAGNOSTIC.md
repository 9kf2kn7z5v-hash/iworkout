# IW-01-DEPLOYMENT — 01 · Diagnostic de la configuration et du déploiement

Date : 20 décembre 2026. Périmètre : fiabilisation de la compilation, de la signature,
de l'installation et du lancement d'iWorkout sur iPhone 16 Pro (iOS 27.4) et
Apple Watch Series 7 (watchOS 26.6.1), sous Xcode 27.3 / XcodeGen 2.49.1.

Chaque constat est étiqueté **CONFIRMÉ** (preuve citée) ou **HYPOTHÈSE**, avec son
niveau de preuve : DIRECT (exécuté/lu ce jour), DIRECT_SOURCE (source lue),
DIRECT_CONFIGURATION (configuration lue), DOCUMENTATION_APPLE, INFERRED.
Identifiants masqués par convention de revue (team IDs, UDID, préfixe de bundle).

## 1. Environnement observé (DIRECT — devicectl / xcodebuild, 20/12)

| Élément | Valeur |
|---|---|
| Xcode | 27.3 (27C47), Swift 6 strict (SWIFT_VERSION 6.0) |
| XcodeGen | 2.49.1 |
| macOS | 27.3 |
| SDK | iOS 27.3, watchOS 27.3 |
| iPhone 16 Pro (iPhone17,1) | appairé, démarré, mode développeur activé, iOS 27.4 |
| Apple Watch Series 7 (Watch6,9) | appairée, démarrée, watchOS 26.6.1 |
| Compte Apple | équipe personnelle **gratuite** (2 certificats « Apple Development » valides) |
| Cibles minimales | iOS 17.0 / watchOS 10.0 (conforme — la Series 7 ne supporte pas watchOS 27) |

## 2. Constats CONFIRMÉS

### D1 — Profils de provisioning sans plateforme watchOS (cause du refus d'installation depuis l'app Watch)

- **Preuve (DIRECT)** : les 6 profils présents localement sont tous nommés
  « iOS Team Provisioning Profile: … » et portent `Platform: [iOS, xrOS, visionOS]` —
  aucun ne contient watchOS, y compris celui du bundle ID de l'app watch
  (`fr.***.iworkout.watchapp`, profil créé 15/12). Tous expirent le **22/12/2026**
  (durée de vie 7 jours d'une équipe personnelle).
- **Origine identifiée** : la signature automatique de l'équipe personnelle enregistre
  les App IDs en **plateforme iOS** lors du build, même lorsque la cible a
  `SDKROOT = watchos` (vérifié DIRECT_CONFIGURATION : la cible watch porte bien
  `SDKROOT = watchos` dans le pbxproj généré, et son App ID reste de plateforme iOS).
  Le portail « Certificates, Identifiers & Profiles » est inaccessible aux comptes
  gratuits (« only for developers enrolled in a developer program » — vérifié 15/12),
  donc aucun App ID watchOS ne peut être créé/corrigé manuellement.
- **Conséquence** : l'installateur de la montre refuse l'enregistrement d'un compagnon
  non « trusté » (« App … is not trusted so it cannot be installed », logs appconduitd
  de la mission de déploiement 15-16/12) → l'installation FRAÎCHE depuis l'app Watch
  échoue ; l'installation directe Mac → montre (devicectl) fonctionne.
- **Ouverture** : l'hypothèse H1 (un target watch NATIF du template officiel obtiendrait
  la plateforme watchOS même en équipe gratuite) est testée ce jour via un projet de
  référence généré par le template (voir §4).

### D2 — Embarquement du compagnon dans le layout legacy `Watch/` (bug XcodeGen #1613)

- **Preuve (DIRECT_SOURCE)** : XcodeGen 2.49.1 génère la phase « Embed Watch Content »
  avec `dstPath = "$(CONTENTS_FOLDER_PATH)/Watch"` et `dstSubfolderSpec = 16` (source
  `PBXProjGenerator.swift`, non corrigée en amont ; issue #1613 ouverte). Depuis
  Xcode 26, l'installateur exige `PlugINS/` (`dstSubfolderSpec = 13`) :
  « …is a Foundation extension and must be embedded in the parent app bundle's PlugINS
  directory… ».
- **Conséquence** : le projet compensait par un patch post-génération
  (`scripts/patch-watch-integration.py`), puis par un déplacement post-build
  (`scripts/post-process-ios-app.py`, `PlugINS/` → `Watch/` + re-signature hôte).
  Double déviation : XcodeGen n'est plus la seule source de vérité, et le bundle du
  16/12 contenait les deux dossiers (duplication).
- **Correction possible native** : l'option `copy: {destination: plugins}` de
  XcodeGen génère directement la phase spec 13 (vérifié DIRECT par génération).

### D3 — Scheme watch : actions Test/Launch/Pointées vers le framework partagé

- **Preuve (DIRECT_SOURCE + génération)** : sans option explicite, XcodeGen pointe les
  MacroExpansion du scheme vers `iWorkoutShared.framework` (réordonnancement des
  cibles de build : dépendances d'abord) → « mismatched platform » au ⌘R, et un
  LaunchAction sans runnable réel (l'installation ⌘R était silencieusement inerte).
- **Correction native** : `run.executable` + `run.macroExpansion` + `test.macroExpansion`
  dans `project.yml` (vérifié DIRECT : le scheme généré porte un
  `BuildableProductRunnable` + MacroExpansion sur l'app watch).

### D4 — Type de produit `application.watchapp2` inutilisable sous Xcode 27.3

- **Preuve (DIRECT, reproduit ce jour)** : build d'un projet éphémère identique avec
  `type: application.watchapp2` → `error: Multiple commands produce '…/iWorkout.app/iWorkout'`
  (le binaire stub du SDK pour ce type entre en conflit avec l'exécutable compilé).
- **Conséquence** : le type `application` générique sur watchOS (avec
  `SUPPORTED_PLATFORMS = "watchos watchsimulator"`, rpath `@executable_path/Frameworks`,
  marqueur `WKApplication = true`) est la voie viable — c'est la configuration actuelle,
  cohérente avec le single-target moderne (TN3157). Pas de migration WatchKit legacy.

### D5 — Clé `NSLocationWhenInUseUsageDescription` absente des deux Info.plist

- **Preuve (DIRECT_CONFIGURATION + DOCUMENTATION_APPLE)** : `LocationService.start()`
  (côté montre, appelé par `WorkoutEngine` au démarrage de séance) appelle
  `requestWhenInUseAuthorization()` ; aucun plist ne déclarait la clé. Doc Apple :
  « Authorization requests fail immediately if the required keys aren't present » →
  la demande d'autorisation localisation échoue immédiatement et le tracé GPS d'une
  séance live serait vide. Le README annonçait « localisation always-and-when-in-use »
  sans aucune clé correspondante (écart déjà signalé par l'audit IW-00).
- **Correction** : clé ajoutée aux plists watch ET iOS (la montre demande via l'iPhone
  compagnon ; les retours terrain indiquent que les deux plists sont consultés).

### D6 — `UIBackgroundModes: location` absent

- **Preuve (DIRECT_CONFIGURATION + DOCUMENTATION_APPLE)** : `allowsBackgroundLocationUpdates
  = true` est inefficace sans le mode arrière-plan « location » dans l'Info.plist
  (capacité Background Modes → Location updates). Ajouté sur la cible watch (seule
  l'app watch fait de la localisation en arrière-plan, pendant la séance).

### D7 — WeatherKit : entitlement absent et OBTENU IMPOSSIBLE en équipe gratuite

- **Preuve (DIRECT, message d'erreur Xcode 27.3, reproduit ce jour)** :
  « Cannot create a iOS App Development provisioning profile for "fr.***.iworkout.watchapp".
  Personal development teams, including "…", do not support the WeatherKit capability. »
- **État réel** : le code WeatherKit est intégré (`WatchWeatherService.fetch_current`,
  appelé toutes les 12 min en séance) mais chaque appel échoue silencieusement
  (catch vide, aucune donnée inventée) → **aucune météo live** ; la météo des séances
  passées provient de l'archive Open-Meteo (`ArchiveWeatherService`).
- **Limitation compte gratuit** : WeatherKit requiert l'entitlement
  `com.apple.developer.weatherkit`, indisponible pour les équipes personnelles ;
  avec un compte payant, 500 000 appels/mois sont inclus dans l'adhésion.

### D8 — `scripts/deploy-devices.sh` obsolète

- **Preuve (DIRECT_CONFIGURATION)** : team ID ancien (celui affiché dans Xcode, refusé
  par le build), bundle watch ancien (`…watchkit-extension`), produit ancien
  (`iWorkout.watchapp`), sans embarquement ni post-traitement. Inutilisable tel quel.
- **Correction** : réécrit comme procédure unique (voir CORRECTIONS.md §3).

### D9 — `scripts/install-watch.sh` avec UDID codé en dur

- **Preuve (DIRECT_CONFIGURATION)** : identifiant de la montre en dur + chemin relatif.
- **Correction** : retiré ; sa fonction (install + lancement montre) est intégrée au
  script consolidé avec détection dynamique des appareils.

### D10 — Dossier orphelin `Watch/WatchDonor/`

- **Preuve (DIRECT)** : vestige d'expérimentation (marqueur legacy `WKWatchKitApp`),
  non référencé par `project.yml` ni par le pbxproj. Retiré.

### D11 — Durée de vie 7 jours des profils d'équipe personnelle

- **Preuve (DIRECT)** : expiration 22/12/2026 lue dans les 6 profils ; chaque
  re-signature côté iPhone exige une re-confiance du développeur (Réglages → Général →
  VPN et gestion des appareils) — refus de lancement observé ce jour avant confiance :
  « its profile has not been explicitly trusted by the user ».
- **Conséquence opérationnelle** : reconstruire et réinstaller au moins 1 fois/semaine ;
  le script consolidé détecte explicitement l'expiration (< 3 jours) et les échecs
  de signature/connexion/installation/lancement.

### D12 — Commentaire erroné dans `project.yml` (xcodeVersion)

- **Preuve (DIRECT_SOURCE)** : `options.xcodeVersion` ne sert qu'à écrire
  `LastUpgradeCheck`/`LastUpgradeVersion` (source XcodeGen) ; le commentaire « pilote
  l'embarquement du .watchapp dans PlugINS/ » était faux. Corrigé.

### D13 — Tunnel Mac ↔ montre instable

- **Preuve (missions précédentes + observation)** : `RemotePairingError 1001` récurrents ;
  montre éveillée et déverrouillée obligatoire. Le script consolidé relance une fois
  l'installation montre en cas d'échec.

## 3. Ce qui est CONFORME (vérifié, pas à corriger)

- Cible watch single-target moderne (type `application` générique + `WKApplication`) :
  cohérent avec le template Xcode 27.3 (target dédié `com.apple.dt.watchosApplicationTarget`,
  suffixe de bundle `.watchkitapp`, `SKIP_INSTALL = YES`, rpath
  `@executable_path/Frameworks` — lu dans les templates officiels, DIRECT).
  Alignements appliqués : `SKIP_INSTALL = YES` ajouté, clés plist complétées.
- Bundle IDs : 4 IDs distincts justifiés (app iOS, app watch, framework partagé, tests) ;
  aucun ID dupliqué ni expérimental actif.
- HealthKit : entitlements `com.apple.developer.healthkit` présents sur les deux apps,
  justifications NSHealth* présentes ; le profil embarqué porte l'entitlement HealthKit
  (y compris `healthkit.background-delivery`, ajouté automatiquement par Xcode).
- Architectures : binaire watch arm64 + arm64_32 (correct pour la Series 7).
- Signatures : `codesign --verify --deep --strict` OK sur les bundles iOS et watch
  (frameworks embarqués inclus), team correcte.
- Compilations Swift 6 strict iOS + watchOS : BUILD SUCCEEDED (voir TESTS-BUILDS.md).

## 4. Hypothèses en cours de test (résultats dans VALIDATION-PHYSIQUE.md)

| # | Hypothèse | Statut |
|---|---|---|
| H1 | Un target watch **natif** (template officiel) obtient un profil de plateforme **watchOS** même en équipe gratuite → débloquerait l'installation fraîche depuis l'app Watch sans compte payant | À tester (projet de référence RefWatch) |
| H2 | L'app Watch (iPhone) détecte le compagnon embarqué dans `PlugINS/` **sans** post-traitement → suppression de `post-process-ios-app.py` | À tester (liste de l'app Watch après installation du bundle natif) |
| H3 | Avec les clés localisation ajoutées, la demande d'autorisation s'affiche et le tracé GPS d'une séance live fonctionne sur la Series 7 | À tester (séance de test) |

## 5. Synthèse

La configuration était fonctionnelle mais maintenue par trois contournements
(patch post-génération, patch de scheme, déplacement post-build) et portait quatre
déficits d'entitlements/clés (localisation ×2, WeatherKit, background location).
Les corrections natives XcodeGen suppriment deux des trois contournements ; le troisième
(post-traitement du layout) est tranché par le test H2. Le blocage restant structurel
(profils sans watchOS, WeatherKit) relève du compte développeur : les conditions de
résolution définitive sont documentées dans PROCEDURE-INSTALLATION.md §6.
