# IW-01-DEPLOY-FIX — 01 · Inventaire de l'environnement

Date : 20 décembre 2026. Périmètre : étape 2 de la mission
IW-01-DEPLOY-FIX (installation d'iWorkout sur Apple Watch depuis l'application
Watch de l'iPhone). Identifiants masqués par convention de revue (team ID,
UDID, préfixe de bundle). Niveaux de preuve : DIRECT (commande exécutée ce
jour), DIRECT_SOURCE (doc lue ce jour), DIRECT_CONFIGURATION (fichier lu).

## 1. Versions et outils (DIRECT)

| Élément | Valeur |
|---|---|
| macOS | 27.3 (build 26C60) |
| Xcode | 27.3 (build 27C47) |
| Developer directory | `/Applications/Xcode.app/Contents/Developer` |
| SDK iOS | 27.3 (`iphoneos27.3`) + simulateur |
| SDK watchOS | 27.3 (`watchos27.3`) + simulateur |
| XcodeGen | 2.49.1 |
| Swift | 6 strict (SWIFT_VERSION 6.0 dans project.yml) |
| Cibles minimales | iOS 17.0 / watchOS 10.0 |

Compatibilité (documentation Apple « Xcode system requirements »,
DIRECT_SOURCE) : Xcode 27.x exige macOS 27.x — conforme (macOS 27.3). La
Series 7 reste sous **watchOS 26.6.1** ; aucune tentative de mise à niveau
sous watchOS 27 (interdit par le mandat, et non supporté par la Series 7).

## 2. Appareils (DIRECT — `devicectl list devices` + `device info details`)

| Appareil | Modèle | OS | Appairage | Mode développeur |
|---|---|---|---|---|
| iPhone 16 Pro de Grimm | iPhone17,1 | iOS 27.4 | paired, booted | Enabled (1) |
| Apple Watch de Mohamed | Watch6,9 (Series 7) | watchOS 26.6.1 | paired, booted | Enabled (1) |

La montre est jumelée à l'iPhone appairé au Mac (vérifié par l'état `paired`
des deux côtés et l'historique de déploiements directs réussis).

## 3. Signature (DIRECT — `security find-identity -v -p codesigning`)

- 2 identités valides « Apple Development » pour le même compte
  (affichées avec l'identifiant court `[TEAM-DISPLAY]`).
- L'ID de provisioning effectif utilisé par les builds est `[TEAM]`
  (cf. `DEVELOPMENT_TEAM` de `project.yml`) ; l'identifiant court affiché
  dans Xcode (`[TEAM-DISPLAY]`) est refusé par le build (constat IW-01).
- Les 2 certificats sont ceux stabilisés par la corrective C02 ; aucun
  certificat n'a été révoqué ni créé dans le cadre de cette mission.

## 4. Profils de provisioning locaux (DIRECT_CONFIGURATION — 7 profils lus)

Tous sont des « iOS Team Provisioning Profile », équipe `[TEAM]`,
`IsXcodeManaged = true`, expiration **22/12/2026** (sauf le dernier,
27/12) — durée de vie 7 jours d'une équipe personnelle.

| Bundle ID (masqué) | HealthKit | Appareils | Créé |
|---|---|---|---|
| fr.***.iworkout | oui | 1 | 15/12 14:29 |
| fr.***.iworkout.watchkit-extension | oui | 2 | 15/12 16:25 |
| fr.***.iworkout.watchkit-app | oui | 2 | 15/12 16:31 |
| fr.***.iworkout.watchapp | oui | 2 | 15/12 19:55 |
| fr.***.iworkout.watch | non | 2 | 15/12 20:29 |
| fr.***.iworkout.watchos | non | 2 | 15/12 20:30 |
| fr.***.refwatch | non | 2 | 20/12 13:08 |

Tous portent `Platform: [iOS, xrOS, visionOS]`. **Conformément à l'étape 1 de
la mission, cette valeur n'est pas retenue comme preuve d'incompatibilité** :
la documentation officielle citée ci-dessous prévoit que la catégorie
« iOS App Development » couvre les applications watchOS.

## 5. Documentation officielle applicable (DIRECT_SOURCE, lue ce jour)

https://developer.apple.com/help/account/provisioning-profiles/create-a-development-provisioning-profile

> « Under Development, select the type of provisioning profile you want to
> create … **iOS App Development: For iOS and watchOS apps and App Clips.** »

Conséquence méthodologique : un profil de développement de catégorie
« iOS App Development » est la catégorie **normale et attendue** pour une app
watchOS signée en développement. Le champ `Platform` du payload ne fait pas
foi de la compatibilité installateur ; seul un test d'installation réel
(étapes 3 et 5) tranche.

## 6. État Git et isolation (DIRECT)

- Arborescence propre avant démarrage ; HEAD `9c12736` (main).
- Travaux C01/C02/C03 commités : sauvegarde C01 `bf5ad2c`, corrective C02
  `60f2c52`, corrective C03 `8293724` (+ consigne `9c12736`).
- Branche dédiée créée : `fix/iw-01-deploy-fix` (pointée sur `9c12736`).
- Aucune session xcodebuild/xcodegen/swift-frontend concurrente détectée
  (`ps aux`) ; chantier isolé.
- Aucun reset/clean destructif, aucun push, aucun commit d'historique
  réécrit ; aucun identifiant applicatif iWorkout modifié.

## 7. État des produits compilés courants (anomalies relevées à l'inventaire)

Le produit iOS dans `.deploy-derived` (build C03 du 20/12 15:13) contient
**deux** copies du compagnon watch :

- `PlugINS/iWorkout.app` — 20/12 15:13 (build courant, layout natif) ;
- `Watch/iWorkout.app` — 16/12 09:44 (vestige du post-traitement legacy).

`(A1)` Ce doublon viole le critère de l'étape 8 (« un seul bundle watchOS
embarqué »). Il provient d'un build incrémental : le déplacement
`PlugINS/ → Watch/` effectué le 16/12 par `scripts/post-process-ios-app.py`
n'a jamais été nettoyé, puis le build du 20/12 a ré-embarqué dans `PlugINS/`.

Autres constats d'inventaire :

- `(A2)` `scripts/post-process-ios-app.py` n'est appelé par **aucun** script
  actif (`deploy-devices.sh` vérifié ligne à ligne) ; il est en legacy.
- `(A3)` Le framework `iWorkoutShared.framework` en produit autonome
  (Build/Products) n'est pas signé ; la copie embarquée dans
  `iWorkout.app/Frameworks/` est signée (équipe correcte). À comparer au
  comportement du témoin natif (étape 6).
- `(A4)` `devicectl device info apps` renvoie une liste **vide** sur la
  montre (fonctionne normalement sur l'iPhone : iWorkout y est listé) —
  limitation d'énumération watchOS ; la présence/absence d'un bundle sur la
  montre sera vérifiée par probe de lancement + contrôle visuel.
- `(A5)` `devicectl` ne propose aucune commande de flux de journaux
  d'appareil ; `sysdiagnose`/`diagnose` sont défaillants dans cet
  environnement (constat CR-2 de la corrective C01). La capture des logs
  d'appareil passe par Console.app (GUI utilisateur), étape 3.

## 8. Hypothèses ouvertes (étape 1 — aucune n'est retenue sans preuve)

| # | Hypothèse | Statut |
|---|---|---|
| H1 | Configuration incorrecte des targets (type de produit, settings) | Ouverte |
| H2 | Association iPhone/Watch incorrecte (WKCompanion…, layout) | Ouverte |
| H3 | Structure du bundle incorrecte (doublon A1 ?) | Ouverte |
| H4 | Signature ou entitlements incompatibles | Ouverte |
| H5 | Problème de confiance développeur | Ouverte |
| H6 | Limitation ou anomalie de l'équipe gratuite | Ouverte |
| H7 | Anomalie propre à Xcode 27.3 | Ouverte |
| H8 | Artefact post-build modifiant le bundle (post-process legacy) | Ouverte |
