# IW-00-AUDIT — 05 · Diagnostic Apple Watch (installation Series 7 / watchOS 26)

Date : 20 décembre 2026. Symptôme déclaré : « l'application ne s'installe pas correctement
sur une Apple Watch Series 7 sous watchOS 26 ». Ce rapport distingue **causes confirmées**
(preuves citées) et **hypothèses**. Aucune modification n'a été effectuée.

## 1. Matériel et systèmes observés (DIRECT — devicectl, 20/12)

| Élément | Observation |
|---|---|
| Apple Watch Series 7 (Watch6,9) | appairée (`paired`), transport localNetwork/tcp, **watchOS 26.6.1**, bootée |
| iPhone 16 Pro (iPhone17,1) | appairé, booted, Developer Mode activé, **iOS 27.4** |
| Tunnel Mac ↔ montre | **timeout observé à chaud** pendant l'audit (`RemotePairingError 1001`) ; la montre doit être éveillée/déverrouillée et proche du Mac (limite connue documentée depuis la mission de déploiement) |
| Simulateurs | **aucun runtime watchOS installé** (seul iOS 27.3) → pas de capture ni de test watch sur simulateur possible dans cet environnement |

Écart de version notable : iPhone **27.4** / montre **26.6.1** (la montre est en retard
d'une majeure ; l'app cible watchOS 10 minimum, donc compatible des deux côtés —
DOCUMENTATION_APPLE : Xcode 27 supporte le debug on-device watchOS 10+).

## 2. Outillage et SDK (DIRECT)

- Xcode 27.3 (27C47), Swift 6.4.4, macOS 27.3. SDK watchOS 27.3.
- Cible de déploiement watchOS : **10.0** (project.yml). Xcode 27 impose un minimum de
  9.0 pour watchOS (vérifié DOCUMENTATION_APPLE / issue communautaire) → conforme.
- Le produit watch compilé est un binaire universel **arm64 + arm64_32**
  (DIRECT : `codesign -dv`) — correct pour la Series 7 (S7 = arm64).

## 3. Compte développeur, certificats et profils (DIRECT)

- Compte : **équipe personnelle gratuite** (Personal Team). Identité affichée dans Xcode
  `372V****` ; ID réellement utilisé par le build `33UUY9****` (le premier est refusé par
  le build — commentaire project.yml, confirmé par les notes de mission).
- Certificats : 2 identités « Apple Development » valides du compte personnel
  (email masqué).
- **Provisioning profiles présents localement : 6 — tous « iOS Team Provisioning Profile »,
  tous avec `Platform: [iOS, xrOS, visionOS]`, AUCUN ne contient la plateforme watchOS.**
  Y compris celui du bundle ID courant de l'app watch
  (`fr.belmokhtar.iworkout.watchapp`, entitlements HealthKit présent).
- **Les 6 profiles expirent le 22/12/2026** (durée de vie 7 jours d'une équipe
  personnelle — DOCUMENTATION_APPLE : App IDs et profiles d'équipe personnelle expirent
  après 7 jours ; 3 appareils max ; 3 apps max par appareil ; 10 App IDs max).
- L'historique des 6 profiles (`.watchkit-app`, `.watchkit-extension`, `.watchos`,
  `.watch`, `.watchapp`, `.iworkout`) matérialise les expérimentations de bundle ID de
  décembre ; chaque tentative a produit un profil **plateforme iOS**.
- Le portail « Certificates, Identifiers & Profiles » est **inaccessible aux comptes
  gratuits** (« This resource is only for developers enrolled in a developer program » —
  vérifié le 15/12, notes de mission ; cohérent DOCUMENTATION_APPLE).

## 4. Configuration des cibles (DIRECT_CONFIGURATION — project.yml, plists, pbxproj)

- Cible watch `iWorkoutWatchApp` : type **application générique** sur plateforme watchOS
  (pas de type produit watch natif — voir §7), bundle `fr.belmokhtar.iworkout.watchapp`,
  produit `iWorkout.app`.
- Marqueurs obligatoires (chacun corrige un bug documenté) :
  - `WKApplication = true` dans l'Info.plist du bundle watch (marqueur single-target
    moderne ; `WKWatchKitApp` = conteneur legacy → erreur installateur 133 « WatchKit 1.0 ») ;
  - `WKCompanionAppBundleIdentifier = fr.belmokhtar.iworkout` (association au compagnon —
    requis sur appareil physique, DOCUMENTATION_APPLE) ;
  - `LD_RUNPATH_SEARCH_PATHS += @executable_path/Frameworks` (sinon crash dyld
    « Library not loaded: iWorkoutShared.framework ») ;
  - `SUPPORTED_PLATFORMS = "watchos watchsimulator"` (sinon le GUI Xcode traite la cible
    comme iOS).
- Entitlements watch : `com.apple.developer.healthkit = true` uniquement.
- L'app iOS embarque le bundle watch en dépendance `embed: true` (phase « Embed Watch
  Content » patchée vers `PlugINS/` — spec 13 — par `scripts/patch-watch-integration.py`,
  exigence Xcode 16+/XcodeGen #1613), puis `scripts/post-process-ios-app.py` le **déplace
  dans `Watch/iWorkout.app`** et re-signe l'app hôte (layout que l'app Watch détecte).
  ⚠️ Le bundle iOS du 16/12 contient encore les deux dossiers (`PlugINS/` et `Watch/`) —
  résidu de plusieurs builds successifs sans nettoyage.
- Dossier orphelin `Watch/WatchDonor/` (marqueur legacy `WKWatchKitApp`) : non référencé
  par le projet (vestige d'expérimentation).

## 5. Chemins d'installation et résultats (causes confirmées)

### 5.1 Installation depuis l'app Watch (iPhone) — REFUSÉE (confirmé)
- Erreur observée dans les logs iPhone (appconduitd, mission de déploiement 15-16/12) :
  **« App fr.belmokhtar.iworkout.watchapp is not trusted so it cannot be installed »**.
- Cause racine (confirmée par inspection directe ce jour) : le profil embarqué dans le
  bundle watch porte les plateformes `[iOS, xrOS, visionOS]` **sans watchOS** → la montre
  ne peut pas faire confiance au développeur pour un bundle watchOS.
- Conséquence opérationnelle : l'app n'apparaît que si elle est déjà installée sur la
  montre ; le bouton « Installer » de l'app Watch ne fonctionne qu'en réinstallation.
- État actuel aggravant : **l'app compagnon n'est plus installée sur l'iPhone**
  (DIRECT : `devicectl device info apps` → liste vide), donc l'app Watch n'a même pas de
  compagnon à proposer.

### 5.2 Installation directe via devicectl — FONCTIONNE (confirmé, contournement)
- `./scripts/install-watch.sh` : `xcrun devicectl device install app --device <montre>
  .deploy-derived/Build/Products/Debug-watchos/iWorkout.app` puis lancement.
- Vérifié le 16/12 (commit `0171082` « déploiement physique vérifié ») : app installée,
  lancée (PID confirmé), interface validée par l'utilisateur.
- **Ce contournement n'est PAS une résolution définitive** : il contourne la validation de
  confiance de l'app Watch ; chaque profil expirant sous 7 jours, il faut reconstruire et
  réinstaller régulièrement, et la montre ne peut pas « faire confiance » au développeur
  de façon durable.

### 5.3 ⌘R Xcode vers la montre — INERTE (confirmé, quirk GUI)
- Le build réussit mais la phase d'installation ne fait rien (aucune activité CoreDevice
  dans les logs, aucune erreur affichée) — documenté dans les notes de mission ; aucun
  moyen fiable de reproduction supplémentaire disponible pendant cet audit (GUI Xcode non
  actionnable par l'agent).

## 6. Pourquoi le profil est-il de plateforme iOS ? (analyse)

**Fait** : toutes les tentatives d'enregistrement d'App ID pour ce compte ont produit des
profiles plateforme iOS, y compris pour le bundle ID dédié watch.
**Hypothèse principale** (non démontrable sans accès au portail, verrouillé pour les
comptes gratuits) : lors de la signature automatique d'une équipe personnelle,
l'enregistrement de l'App ID se fait en plateforme iOS lorsque le type de cible n'est pas
un type produit watch natif (ici : `application` générique sur watchOS) ou lorsque le
bundle ID a déjà été enregistré dans un contexte iOS lors des expérimentations
précédentes. Le projet a lui-même constaté que l'ancien bundle ID
(`…watchkit-app`) était « enregistré comme app ID iOS côté team ».
**À noter** : le type `application` générique sur watchOS correspond au template
single-target moderne d'Xcode 14+ (DOCUMENTATION_APPLE : migration single-target ;
TN3157) — ce choix n'est donc pas intrinsèquement incorrect ; c'est la **combinaison
équipe gratuite + historique d'enregistrement des App IDs** qui bloque l'obtention d'un
profil watchOS.

## 7. Types de produits watch et Xcode 27 (DOCUMENTATION_APPLE + specs build)

- `com.apple.product-type.watchkit2-extension` : **désactivé en erreur** dès la cible
  watchOS ≥ 9.2 (« WatchKit extensions are no longer supported. Migrate your WatchKit
  extension to a single-target watchOS app » — spec de build Apple open source ;
  dépréciation `WKExtension`/`WKExtensionDelegate` dans les release notes watchOS 27).
  La cible dual-target ne peut donc plus être construite avec notre cible 10.0.
- `com.apple.product-type.application.watchapp2` : toujours présent dans les specs, mais
  avec binaire stub SDK (`PRODUCT_TYPE_HAS_STUB_BINARY`) ; le projet documente un conflit
  systématique « Multiple commands produce » lorsqu'on l'utilise ici (expérimentation
  reproduite sur projet de référence — COMMENT_ONLY, non re-testé pendant cet audit).
- Le template single-target moderne utilise le type `application` générique sur watchOS
  (c'est le cas du projet) — cohérent.

## 8. Compatibilité des frameworks sur Series 7 / watchOS 26 (DIRECT_SOURCE + docs)

| Framework | Exigence | Série 7 (watchOS 26.6.1) |
|---|---|---|
| HealthKit (HKWorkoutSession, builder, `runningPower`, `runningStrideLength`) | watchOS 9.2+ (puissance/pas) | ✅ |
| WeatherKit | watchOS 9+ | ✅ |
| WatchConnectivity | watchOS 6+ | ✅ |
| CoreMotion (boussole), WKInterfaceDevice (batterie) | natif | ✅ |
| Single-target + héritage des permissions HealthKit du compagnon | watchOS 9.2+ (TN3157) | ✅ (cible 10.0) |
| Altimètre barométrique | matériel S7 | présent mais **non utilisé** (altitude GPS retenue) |

Aucune API postérieure à watchOS 10 n'est utilisée (aucune annotation `@available` dans
le code ; le compilateur en mode strict avec cible 10.0 l'aurait imposé) — DIRECT (grep).

## 9. Synthèse causes confirmées vs hypothèses

| # | Constat | Statut |
|---|---|---|
| C1 | Profil du bundle watch sans plateforme watchOS → installation depuis l'app Watch refusée (« not trusted ») | **CONFIRMÉ** (logs appconduitd 15/12 + inspection des 6 profiles ce jour) |
| C2 | Portail Identifiers inaccessible en compte gratuit → impossible de créer/corriger un App ID watchOS soi-même | **CONFIRMÉ** (vérifié 15/12, cohérent docs Apple) |
| C3 | Contournement devicectl fonctionnel (install + lancement) | **CONFIRMÉ** (16/12, commit 0171082) |
| C4 | Profils à durée de vie 7 jours (expiration 22/12/2026) → réinstallations périodiques obligatoires | **CONFIRMÉ** (dates lues dans les profiles) |
| C5 | ⌘R Xcode vers la montre silencieux (build OK, installation inerte) | **CONFIRMÉ** (logs mission 15-16/12 ; quirk GUI non re-testable par l'agent) |
| C6 | Compagnon iOS absent de l'iPhone aujourd'hui → l'app Watch n'a rien à proposer | **CONFIRMÉ** (devicectl ce jour) |
| H1 | L'enregistrement des App ID en plateforme iOS provient du type de cible générique et/ou de l'historique des bundle IDs expérimentés | **HYPOTHÈSE** (cohérent avec les faits, non démontrable sans portail payant) |
| H2 | Le retard de la montre (watchOS 26.6.1 vs SDK 27.3) aggraverait l'installation | **HYPOTHÈSE FAIBLE** — aucune indication d'incompatibilité (cible 10.0, binaire universel correct) ; à écarter par mise à jour de la montre avant toute autre conclusion |
| H3 | Instabilité du tunnel Mac↔montre cause des échecs d'installation | **PARTIELLEMENT CONFIRMÉ** comme facteur d'échec ponctuel (timeouts observés ce jour) mais pas comme cause du refus « not trusted » |

## 10. Pistes de résolution (à décider en pilotage — aucune exécutée ici)

1. **Correction définitive connue** : compte Apple Developer payant + création/explicitation
   d'un App ID **watchOS** pour `fr.belmokhtar.iworkout.watchapp` (capacité WatchKit)
   → profil plateforme watchOS → installation fraîche depuis l'app Watch + confiance
   durable (1 an).
2. À tester avant tout investissement : mettre la montre à jour (watchOS 27.x) pour
   écarter H2.
3. Hygiène : nettoyer le bundle iOS (double `PlugINS/` + `Watch/`), supprimer
   `Watch/WatchDonor/`, réécrire ou retirer `scripts/deploy-devices.sh` (obsolète).
4. Contraintes permanentes du compte gratuit à intégrer au plan : 7 j (profils),
   3 apps/appareil, 10 App IDs (≈ 6 utilisés), re-confiance développeur après
   chaque re-signature côté iPhone.
