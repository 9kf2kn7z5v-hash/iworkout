# IW-01-DEPLOYMENT — 02 · Corrections apportées

Date : 20 décembre 2026. Référentiel : commit de référence `981164f` (état avant
mission). Identifiants masqués par convention de revue.

## 1. `project.yml` (source de vérité XcodeGen)

| # | Correction | Fichier/lieu | Justification (→ DIAGNOSTIC) |
|---|---|---|---|
| C1 | Embarquement du compagnon watch : ajout `copy: {destination: plugins, subpath: ""}` sur la dépendance `iWorkoutWatchApp` de la cible iOS | cible `iWorkout` → dependencies | D2 — phase spec 13 (`PlugINS/`) générée nativement ; supprime le patch post-génération du layout legacy `Watch/` (spec 16) refusé par les installateurs Xcode 26+ |
| C2 | Scheme `iWorkout-Watch` : ajout `run.executable: iWorkoutWatchApp`, `run.macroExpansion: iWorkoutWatchApp`, `test.macroExpansion: iWorkoutWatchApp` | schemes | D3 — actions Test/Launch/Profile pointent l'app (BuildableProductRunnable réel) au lieu du framework partagé ; ⌘R opérationnel sans patch |
| C3 | Clé `NSLocationWhenInUseUsageDescription` ajoutée aux Info.plist **watch et iOS** | cibles `iWorkout` + `iWorkoutWatchApp` → info.properties | D5 — sans la clé, `requestWhenInUseAuthorization()` échoue immédiatement (doc Apple) et le tracé GPS est vide |
| C4 | `UIBackgroundModes: [location]` ajouté à l'Info.plist **watch** | cible `iWorkoutWatchApp` → info.properties | D6 — requis pour `allowsBackgroundLocationUpdates` (tracé continu en séance) |
| C5 | `SKIP_INSTALL: YES` ajouté à la cible watch | cible `iWorkoutWatchApp` → settings | Alignement sur le template officiel Xcode 27.3 (cible watch single-target) |
| C6 | Commentaire `xcodeVersion` corrigé | options | D12 — ce paramètre n'affecte que LastUpgradeCheck/LastUpgradeVersion, pas l'embarquement |

Aucun changement de bundle ID, de team, d'architecture ou de type de produit :
le type `application` générique sur watchOS est conservé (D4 — le seul type viable
sous Xcode 27.3 ; pas de migration WatchKit legacy).

## 2. Suppression des contournements devenus inutiles

| Script | Statut | Vérification préalable |
|---|---|---|
| `scripts/patch-watch-integration.py` | **supprimé** | Les deux corrections qu'il appliquait (embed spec 13, MacroExpansion du scheme) sont désormais natives dans `project.yml` (C1, C2) ; génération vérifiée : pbxproj avec `dstSubfolderSpec = 13` et scheme avec runnable app, sans patch |
| `scripts/install-watch.sh` | **supprimé** | UDID codé en dur (D9) ; fonction reprise par `deploy-devices.sh install` avec détection dynamique |
| `Watch/WatchDonor/` | **supprimé** | Dossier orphelin non référencé (D10) |
| `scripts/post-process-ios-app.py` | **conservé provisoirement** | Son utilité (déplacement `PlugINS/` → `Watch/`) est tranchée par le test H2 : si l'app Watch détecte le compagnon dans `PlugINS/` (layout natif Xcode 26+), le script est supprimé ; sinon il reste documenté comme contournement |

## 3. `scripts/deploy-devices.sh` réécrit (procédure unique)

Contenu obsolète retiré (team ID ancien, bundles anciens — D8). Nouveau contrat :

```
./scripts/deploy-devices.sh check    -> audit environnement (Xcode, SDK, identités, appareils)
./scripts/deploy-devices.sh build    -> xcodegen generate + builds iOS/watchOS + vérifications
./scripts/deploy-devices.sh install  -> détection appareils + installation + lancement
./scripts/deploy-devices.sh all      -> build + install
```

Points d'hygiène imposés par la mission :

- **Aucun UDID ni chemin codé en dur** : les appareils sont détectés via
  `devicectl list devices --json-output` (filtre : physique + appairé + démarré,
  type `iPhone` / `appleWatch`).
- **Erreurs détectées explicitement** :
  - signature : `codesign --verify --deep --strict` sur chaque bundle + présence du
    profil embarqué + **expiration < 3 jours signalée** (D11) ;
  - connexion : absence d'iPhone/montre appairé et démarré → message d'action précis
    (câble USB, confiance, mode développeur, montre éveillée) ;
  - installation : sortie `devicectl device install app` contrôlée + vérification de
    la présence du bundle ID dans `device info apps` ; une relance automatique en cas
    d'échec (tunnel Mac↔montre capricieux, D13) ;
  - lancement : `device process launch` contrôlé, avertissement explicite si non confirmé.
- Build reproductible : `xcodegen generate` systématique en début de build ;
  vérifié dans une DerivedData neuve (`.deploy-derived-fresh`, TESTS-BUILDS.md §3).

## 4. Non-corrigé (hors périmètre ou bloquant externe)

- **Profils sans plateforme watchOS** (D1) : ne peut être corrigé qu'avec un compte
  Apple Developer payant (portail des App IDs verrouillé en gratuit) — conditions
  documentées dans PROCEDURE-INSTALLATION.md §6. Résultat du test H1 à venir.
- **Entitlement WeatherKit** (D7) : impossible en équipe gratuite (erreur directe
  Xcode) ; le code est conservé tel quel (dégradation silencieuse documentée) —
  aucun algorithme ni écran modifié.
- **⌘R GUI vers la montre** : le scheme porte désormais un runnable réel (C2) ;
  la confirmation GUI est réservée à l'utilisateur (l'agent ne pilote pas Xcode GUI).

## 5. Surface de changement

Fichiers modifiés : `project.yml`, `scripts/deploy-devices.sh`,
`iWorkout.xcodeproj/**` (régénération XcodeGen — artefact de `project.yml`).
Fichiers supprimés : `scripts/patch-watch-integration.py`, `scripts/install-watch.sh`,
`Watch/WatchDonor/`.
Aucune source applicative (Shared/, iOS/, Watch/WatchAppExtension/) modifiée :
les corrections sont purement configuration (plists générés par XcodeGen).
