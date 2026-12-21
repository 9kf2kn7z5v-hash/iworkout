# iWorkout — Notes de reprise

Dernière mise à jour : 16 décembre 2026, ~00:20.
Mission « déploiement physique iPhone 16 Pro + Apple Watch Series 7 » : **terminée** avec une limitation documentée (installation fraîche depuis l'app Watch, contrainte équipe gratuite Apple).

## 1. État actuel (vérifié)

| Élément | État | Preuve |
|---|---|---|
| App iPhone | installée + se lance (confirmé utilisateur) | build final `.deploy-build-ios66.log` |
| App watch | installée + lancée (PID 754) + interface confirmée utilisateur | devicectl db seq 1201, 16/12 00:10 |
| App Watch (Apple) | iWorkout visible dans la liste ; bouton « Installer » fonctionnel seulement si l'app est déjà sur la montre | confirmations utilisateur répétées |
| Tests | 112/112 verts (Swift Testing) | `.deploy-tests-sim13.log` |
| Git | dépôt initialisé, branche main, **zéro commit**, tout est untracked | ne jamais committer sans demande explicite |

## 2. Appareils et environnement

- **iPhone 16 Pro** — UDID `00008140-000C415E0402201C` — iOS 27.3 (build 24C65)
- **Apple Watch Series 7** — UDID `00008301-489A79210E47402E` — watchOS 26.6.1 (build 23U95) — Developer Mode activé
- **Équipe Apple** : `33UUY9GC43` (gratuite), signature automatique. Attention : `372VSQDP67` est l'ID affiché dans Xcode mais le build le refuse (commentaire dans project.yml).
- **Profil stable** : `805d2d84-e5ab-40dd-b85a-1cd35deb82ec` (« iOS Team Provisioning Profile: fr.belmokhtar.iworkout », créé 15/12 15:29, réutilisé par tous les builds).
- Xcode 27 (LastUpgradeVersion 2600), macOS.
- ⚠️ **Tunnel Mac↔montre capricieux** (`RemotePairingError 1001`) : montre éveillée et déverrouillée obligatoire, relancer la commande en cas de timeout. Pour `log collect`, l'iPhone doit être branché en USB.

## 3. Architecture (et pourquoi elle est ainsi)

- Source de vérité : `project.yml` (XcodeGen) → `iWorkout.xcodeproj`. Ne jamais éditer le pbxproj à la main.
- **Après chaque `xcodegen generate` : `python3 scripts/patch-watch-integration.py`** (obligatoire — phase d'embarquement spec 13 + MacroExpansion du scheme).
- Cibles :
  - `iWorkout` (compagnon iOS, bundle `fr.belmokhtar.iworkout`)
  - `iWorkoutWatchApp` (watchOS, bundle `fr.belmokhtar.iworkout.watchapp`, produit `iWorkout.app`)
  - `iWorkoutShared_iOS` / `iWorkoutShared_watchOS` (framework partagé)
  - `iWorkoutSharedTests`
- Schemes : `iWorkout` (iOS) et `iWorkout-Watch` (watch) — renommé le 15/12 (l'ancien « iWorkout Watch » créait une ambiguïté après reboot Xcode : le scheme actif revenait à l'app iOS et le ⌘R vers la montre échouait).
- **Pourquoi la cible watch est une « application » générique** : Xcode 27 a retiré `watchkit2-extension` et `watchapp2` est cassé (conflit de binaire stub systématique, reproduit sur un projet de référence). La cible application + SDKROOT=watchos + TARGETED_DEVICE_FAMILY=4 est la voie viable.
- **Marqueurs obligatoires** (chacun corrige un bug spécifique) :
  - `WKApplication = true` dans l'Info.plist du bundle watch (marqueur moderne ; `WKWatchKitApp` = conteneur legacy → erreur installateur 133 « WatchKit 1.0 »)
  - `LD_RUNPATH_SEARCH_PATHS += @executable_path/Frameworks` sur la cible watch (sans : crash dyld au lancement « Library not loaded: iWorkoutShared.framework »)
  - `SUPPORTED_PLATFORMS = "watchos watchsimulator"` sur la cible watch (sans : le GUI Xcode la traite comme cible iOS)
- **Compagnon embarqué** : xcodebuild le place dans `PlugINS/` (exigence XcodeGen #1613), puis `post-process-ios-app.py` le déplace dans `Watch/iWorkout.app` (layout standard Apple détecté par l'app Watch) et re-signe l'app hôte. Le profil du bundle watch est conservé (la montre l'exige pour enregistrer le compagnon).

## 4. Pipeline qui marche (commandes vérifiées)

### Build iOS complet (avec compagnon embarqué)
```bash
xcodegen generate
python3 scripts/patch-watch-integration.py   # OBLIGATOIRE
xcodebuild -project iWorkout.xcodeproj -scheme iWorkout -configuration Debug \
  -destination "generic/platform=iOS" -derivedDataPath .deploy-derived \
  -allowProvisioningUpdates build
python3 scripts/post-process-ios-app.py      # OBLIGATOIRE
```

### Build watch seul (pour installation directe)
```bash
xcodebuild -project iWorkout.xcodeproj -scheme "iWorkout-Watch" -configuration Debug \
  -destination "generic/platform=watchOS" -derivedDataPath .deploy-derived \
  -allowProvisioningUpdates build
```
(vérifié 16/12 00:15 : `.deploy-build-watch11.log`, BUILD SUCCEEDED)

### Installation sur l'iPhone
```bash
xcrun devicectl device uninstall app --device 00008140-000C415E0402201C fr.belmokhtar.iworkout
xcrun devicectl device install app --device 00008140-000C415E0402201C \
  .deploy-derived/Build/Products/Debug-iphoneos/iWorkout.app
xcrun devicectl device process launch --device 00008140-000C415E0402201C fr.belmokhtar.iworkout
```
⚠️ Chaque réinstallation = nouvelle signature → il faut **re-faire confiance au développeur** sur l'iPhone (Réglages → Général → VPN et gestion des appareils → faire confiance « Apple Development »).

### Installation sur la montre
```bash
./scripts/install-watch.sh
```
(montre éveillée et déverrouillée ; relancer si timeout du tunnel)

### Tests
```bash
xcodebuild -project iWorkout.xcodeproj -scheme iWorkout -configuration Debug \
  -destination "platform=iOS Simulator,name=iPhone 17" -derivedDataPath .deploy-derived test
# 112 tests Swift Testing — dernière passe verte : .deploy-tests-sim13.log
./scripts/run-host-tests.sh     # alternative : logique pure sur hôte macOS (sans simulateur)
./scripts/compile-check.sh      # vérification de compilation swiftc complète (sans xcodebuild)
```

### Collecte de logs iPhone (diagnostic)
```bash
sudo log collect -u 00008140-000C415E0402201C -l 5m -o ~/x.logarchive   # iPhone en USB
sudo chmod -R a+rX ~/x.logarchive        # paquet : ne PAS utiliser chmod 644 (supprime le bit x)
/usr/bin/log show ~/x.logarchive --style compact | grep -i ...
```

## 5. Limitations connues (causes racines identifiées)

1. **Installation FRAÎCHE depuis l'app Watch refusée** (« App fr.belmokhtar.iworkout.watchapp is not trusted so it cannot be installed » — appconduitd, logs iPhone). Cause racine : le profil auto-sign équipe gratuite porte les plateformes `[iOS, xrOS, visionOS]` **sans watchOS** → la montre ne peut pas faire confiance explicitement au développeur. Le portail Identifiers (`developer.apple.com/account/resources`) est verrouillé aux comptes gratuits (vérifié 15/12 : « This resource is only for developers enrolled in a developer program »). Contournement : installation directe (script). Correction définitive : compte Apple payant + activer « WatchKit App » sur l'App ID `fr.belmokhtar.iworkout.watchapp`.
2. **⌘R vers la montre inerte** : après le renommage du scheme, le build réussit mais la phase d'installation ne fait rien (aucune activité CoreDevice dans les logs système, aucune erreur affichée). Cette version d'Xcode n'a plus de menu « Devices and Simulators » dans Window. Contournement : `scripts/install-watch.sh`.
3. **Tunnel Mac↔montre instable** : montre éveillée obligatoire, retries nécessaires.
4. **Réinstaller l'app iPhone** exige de re-faire confiance au développeur (nouvelle signature à chaque build).

## 6. Fichiers clés

| Fichier | Rôle |
|---|---|
| `project.yml` | source de vérité XcodeGen ; réglages watch documentés en commentaire |
| `scripts/patch-watch-integration.py` | OBLIGATOIRE après xcodegen (pbxproj : embed spec 13 + nom produit ; scheme : MacroExpansion) |
| `scripts/post-process-ios-app.py` | OBLIGATOIRE après build iOS (PlugINS/ → Watch/, re-signature hôte, profil conservé) |
| `scripts/install-watch.sh` | install + lancement montre en une commande |
| `scripts/run-host-tests.sh` | tests Swift Testing sur hôte macOS |
| `scripts/compile-check.sh` | vérification de compilation swiftc multiplateforme |
| `scripts/deploy-devices.sh` | ⚠️ **OBSOLÈTE** : ancien team ID (372VSQDP67), ancien bundle watch (…watchkit-extension), ancien nom produit (iWorkout.watchapp), sans post-traitement. Ne pas utiliser — à réécrire ou supprimer. |
| `.deploy-derived/` | artefacts de build (régénérable) |
| `missions/iworkout-deploy/` | `checkpoint.json` (état machine), `rapport-final.md` (rapport COMMUNICABLE), `notes-reprise.md` (ce fichier) |
| `README.md` | doc app : fonctionnalités, règles métier (distance, GPS, allure, VO2max, sync…) |
| `.deploy-build-*.log`, `.deploy-tests-*.log` | preuves de build/tests ; les numéros les plus récents font référence |

## 7. Chaîne de résolution (15-16/12, ce qui a été corrigé et comment)

1. App watch invisible dans la liste de l'app Watch → embarquement dans `Watch/<nom>.app` (post-process) au lieu de `PlugINS/`.
2. Erreur installateur 133 (« WatchKit 1.0 ») → `WKApplication = true` au lieu de `WKWatchKitApp`.
3. Crash au lancement sur la montre (dyld « Library not loaded: iWorkoutShared.framework ») → rpath `@executable_path/Frameworks` manquant sur la cible générique.
4. Erreur GUI « platform doesn't match » → `SUPPORTED_PLATFORMS` + renommage du scheme en `iWorkout-Watch`.
5. Refus d'installation fraîche depuis l'app Watch → cause racine identifiée (profil sans watchOS), documentée, hors périmètre équipe gratuite.

## 8. Pistes de poursuite (missions possibles)

1. **Compte Apple payant** → activer « WatchKit App » sur l'App ID `fr.belmokhtar.iworkout.watchapp` → profil avec plateforme watchOS → débloquer l'installation fraîche depuis l'app Watch (seule issue connue).
2. Enquêter sur le ⌘R silencieux (fenêtre Devices via icône de la barre d'outils en haut à droite ou raccourci ⌘⇧2).
3. Réécrire ou supprimer `scripts/deploy-devices.sh` (obsolète).
4. Commits Git (zéro commit à ce jour — demande explicite requise).
5. Optionnel : renommer le produit watch `iWorkout.app` → `iWorkoutWatch.app` pour lever l'ambiguïté de nommage en DerivedData (deux produits homonymes iOS/watch).

## 9. Règles projet (rappel AGENTS.md)

- Pas de ternaires (if/else explicites), accolades partout, snake_case pour les nouvelles fonctions, un seul return en fin de fonction, conditions positives (pas de négation + continue/break).
- Diff minimal : ne jamais réécrire un fichier entier ; Prettier après chaque modification.
- Commentaires concis (≤ 2-3 lignes).
- Ne jamais lire/modifier/afficher `.env` ni `*.properties` ; ne jamais afficher de secret.
- Git : aucun commit/push/reset/clean sans demande explicite.
- Réponses en français.
