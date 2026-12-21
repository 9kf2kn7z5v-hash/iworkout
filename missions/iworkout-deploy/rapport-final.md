# Rapport final — Déploiement iWorkout (iPhone + Apple Watch)

## Status
COMPLETED — app déployée et lancée sur les deux appareils physiques, preuve vérifiable. Une limitation documentée subsiste (installation *fraîche* depuis l'app Watch, cause racine identifiée, hors périmètre des contraintes équipe gratuite).

## Objective
Déployer iWorkout sur iPhone 16 Pro (iOS 27.3) et Apple Watch Series 7 (watchOS 26.6.1) physiques : installation ET lancement effectifs avec preuves, app watch visible dans la liste de l'app Watch et installable depuis cette liste. Sans désactiver de test ni de fonctionnalité (HealthKit watch inclus).

## Repository state
Dépôt initialisé, aucun commit effectué (aucune demande explicite). L'arborescence de travail contient la solution validée (project.yml, scripts/, bundles dans `.deploy-derived/`).

## Structure
- XcodeGen (`project.yml`) → `iWorkout.xcodeproj` + `python3 scripts/patch-watch-integration.py` après chaque génération.
- Cibles : `iWorkout` (iOS), `iWorkoutWatchApp` (watchOS, type `application` générique, marqueur `WKApplication: true`), `iWorkoutShared_iOS` / `iWorkoutShared_watchOS` (frameworks partagés), `iWorkoutSharedTests`.
- Pipeline build : `xcodebuild` (scheme `iWorkout`, destination iOS générique) → `python3 scripts/post-process-ios-app.py` (déplace le compagnon `PlugINS/iWorkout.app` → `Watch/iWorkout.app`, re-signature hôte) → `devicectl device install app` (iPhone et montre).

## Decisions
1. **Cible watch single-target générique** : les types `watchapp2` / `watchkit2-extension` sont inutilisables ou retirés sous Xcode 27 ; la cible « application » sur SDKROOT watchos est la voie viable.
2. **`WKApplication: true`** dans le plist du bundle watch (marqueur moderne) ; `WKWatchKitApp` marquerait un conteneur legacy refusé par l'installateur (erreur 133).
3. **Compagnon embarqué dans `Watch/iWorkout.app`** : layout standard Apple détecté par l'app Watch (vérifié sur deux bundles tiers fonctionnels). xcodebuild exigeant `PlugINS/` au build, le déplacement est fait par le script de post-traitement.
4. **`LD_RUNPATH_SEARCH_PATHS += @executable_path/Frameworks`** sur la cible watch : sans ce rpath, crash dyld au lancement (« Library not loaded: iWorkoutShared.framework ») — c'était le vrai blocage du lancement sur montre.
5. **`SUPPORTED_PLATFORMS = "watchos watchsimulator"`** déclaré sur la cible watch (le GUI Xcode la traitait sinon comme cible iOS).
6. **Profil de provisioning conservé** dans le bundle watch embarqué (la montre l'exige pour enregistrer le compagnon) ; signature hôte restaurée après déplacement.

## Files
- `project.yml` : rpath + `SUPPORTED_PLATFORMS` sur la cible watch, commentaires corrigés.
- `scripts/post-process-ios-app.py` : déplacement `PlugINS/` → `Watch/` + re-signature hôte (profil conservé).
- `scripts/patch-watch-integration.py` : invariable (embed spec 13 + scheme).
- `iWorkout.xcodeproj` : régénéré + patché.
- `missions/iworkout-deploy/checkpoint.json` : état final.

## Evidence
- Build watch : `.deploy-build-watch10.log` (BUILD SUCCEEDED) ; rpath vérifié par `otool` (4 LC_RPATH dont `@executable_path/Frameworks`).
- Build iOS final : `.deploy-build-ios66.log` (BUILD SUCCEEDED) ; `Watch/iWorkout.app` présent, `WKApplication=true`, profil présent, `codesign --verify --deep --strict` OK.
- Tests : `.deploy-tests-sim13.log` — **112 tests / 25 suites passés** (Swift Testing, TEST SUCCEEDED).
- Montre : installation devicectl (séquence base de données 1187) + lancement → **processus vivant (PID 730)** ; interface visible confirmée par l'utilisateur.
- iPhone : installation devicectl OK + **lancement confirmé par l'utilisateur**.
- App Watch : iWorkout **visible dans la liste** (confirmation utilisateur répétée).
- Diagnostic du refus d'installation fraîche : archive de logs iPhone (`~/iworkout-brick.logarchive`) — `appconduitd` : « App fr.***.iworkout.watchapp is not trusted so it cannot be installed ».

## Validation
- 112/112 tests verts sur le build final ; aucun test désactivé, aucune fonctionnalité retirée.
- Lancement vérifié sur les deux appareils (processus + confirmation utilisateur).
- Diff minimal respecté sur les fichiers source ; formatage Prettier appliqué aux fichiers modifiés.

## Problems
- **Installation fraîche depuis l'app Watch refusée** (bouton « Installer » → rejet immédiat ou stall 60–75 %). Cause racine : la signature automatique de l'équipe gratuite génère pour la cible watch un profil de plateformes `[iOS, xrOS, visionOS]` **sans watchOS** ; la montre ne peut donc pas faire confiance explicitement au développeur. Quand l'app est déjà présente sur la montre, le bouton « Installer » fonctionne (flux de mise à jour). Contournement validé : installation directe Mac → montre via `devicectl` (toujours efficace).
- **⌘R Xcode vers la montre** : après renommage du scheme en « iWorkout-Watch » (l'erreur « platform doesn't match » a disparu), le **build réussit** mais la **phase d'installation est silencieusement inerte** : aucune tentative de connexion à la montre (logs CoreDevice vides), aucune erreur affichée. Spécificité de cette version d'Xcode (le menu « Devices and Simulators » n'existe plus dans le menu Window). Non bloquant : la voie CLI est fiable (`scripts/install-watch.sh`).
- **Tunnel CoreDevice Mac → montre instable** (RemotePairingError 1001 récurrents) : montre éveillée requise, retries nécessaires.

## Security
Signature automatique, équipe de développement personnelle. Aucun mot de passe Apple saisi nulle part. Aucune distribution App Store. Fichiers sensibles (`.env`, `*.properties`) jamais lus ni modifiés.

## Confidentiality
CONFIDENTIALITY_REVIEW=PASS — aucune donnée métier, aucun UDID/hostname/port réel, aucun secret ; identifiants masqués (fr.***.iworkout.*), exemples synthétiques uniquement.

## Risks
- L'installation fraîche depuis l'app Watch restera bloquée tant que le profil watch ne portera pas la plateforme watchOS (nécessite un app ID enregistré pour watchOS côté équipe — ex. compte payant ou enregistrement manuel).
- Mise à jour future de l'app watch : passer par la voie CLI (`devicectl`) jusqu'à résolution du point ci-dessus.

## Next mission (facultative, non démarrée)
1. Corriger le ⌘R Xcode vers la montre (renommer le scheme et/ou le produit watch pour lever l'ambiguïté `iWorkout.app`).
2. Obtenir un profil de provisioning incluant watchOS pour l'app watch et débloquer l'installation fraîche depuis l'app Watch.

## Git summary
Aucun commit effectué (dépôt initialisé, aucune demande explicite de commit).

Mission work has stopped. No next mission was started.
