# IW-01-DEPLOYMENT — 03 · Procédure d'installation unique et reproductible

Date : 20 décembre 2026. Appareils de référence : iPhone 16 Pro (iOS 27.4) +
Apple Watch Series 7 jumelée (watchOS 26.6.1). Xcode 27.3, XcodeGen 2.49.1,
équipe personnelle gratuite. Identifiants masqués par convention de revue.

## 1. Prérequis (vérifiés par `check`)

1. Xcode **complet** (pas CommandLineTools) : `xcodebuild -version` répond.
2. Compte Apple connecté dans Xcode → un certificat « Apple Development » valide
   existe (`security find-identity -v -p codesigning`).
3. iPhone appairé au Mac : câble USB + confiance accordée + **mode développeur
   activé** (Réglages → Confidentialité et sécurité → Mode développeur).
4. Montre : jumelée à l'iPhone appairé, **éveillée et déverrouillée** pendant
   l'installation (le tunnel Mac ↔ montre est capricieux, voir §5).
5. Source de vérité : `project.yml`. Le projet `iWorkout.xcodeproj` est un artefact
   régénéré ; ne jamais l'éditer à la main.

## 2. Procédure standard (une commande)

```bash
./scripts/deploy-devices.sh all
```

Déroulé interne (chaque étape échoue avec un message explicite) :

1. `xcodegen generate` — régénération du projet depuis `project.yml`.
2. Build iOS : `xcodebuild -scheme iWorkout -destination "generic/platform=iOS"
   -derivedDataPath .deploy-derived -allowProvisioningUpdates build`.
3. Build watchOS : `xcodebuild -scheme iWorkout-Watch -destination
   "generic/platform=watchOS" -derivedDataPath .deploy-derived -allowProvisioningUpdates build`.
4. Vérifications : présence des bundles (iOS, watch autonome, compagnon embarqué
   dans `PlugINS/`), `codesign --verify --deep --strict` sur chaque bundle,
   expiration des profils (< 3 jours → avertissement).
5. Détection des appareils (devicectl JSON, aucun identifiant codé en dur).
6. Installation iPhone puis montre (`devicectl device install app`, relance
   automatique une fois en cas d'échec côté montre).
7. Vérification de la présence des deux bundle IDs sur les appareils.
8. Lancement des deux apps (`devicectl device process launch`).

## 3. Confiance développeur sur l'iPhone (vérifié le 20/12, corrective C02)

La re-confiance n'est **pas** requise à chaque build : trois déploiements
successifs complets (build + réinstallation sur place) ont conservé la confiance
sans aucune action (corrective-01 §C5). Elle est déclenchée par un **changement
d'identité de signature** — typiquement la création d'un nouveau certificat
« Apple Development » par Xcode (suppression manuelle, expiration 1 an,
opérations de compte) — ou, à confirmer au renouvellement hebdomadaire des
profils, par un nouveau profil (équipe gratuite, 7 jours).

Le script signale le cas de figure dans sa section « STABILITÉ DE LA
SIGNATURE » :

- « Signature … stable » → rien à faire, lancer l'app normalement.
- « Identité de signature modifiée : re-confiance REQUISE » → effectuer
  **une seule** fois : Réglages → Général → **VPN et gestion des appareils**
  → « Apple Development » → **Faire confiance**, puis ouvrir iWorkout.
- « Nouveau profil… certificat inchangé » → tester le lancement ; si refus,
  re-confier comme ci-dessus.

Sans confiance, le lancement est refusé : « its profile has not been explicitly
trusted by the user » (observé le 20/12 avant confiance).

## 4. Installation depuis l'app Watch (état réel)

- **Installation FRAÎCHE** (app absente de la montre) : **refusée** —
  « App … is not trusted so it cannot be installed » (logs appconduitd). Cause :
  les profils d'équipe personnelle sont de plateforme `[iOS, xrOS, visionOS]` sans
  watchOS (§6). Résultat du test H1 (target natif du template) attendu dans
  VALIDATION-PHYSIQUE.md.
- **Mise à jour** (app déjà présente) : le bouton « Installer » fonctionne.
- **Voie fiable** : la procédure §2 (Mac → montre via devicectl), toujours efficace.

## 5. Dépannage

| Symptôme | Cause / action |
|---|---|
| « no devices found » / timeout montre | Montre éveillée et déverrouillée, proche du Mac ; relancer `install` (le script relance une fois seul). `RemotePairingError 1001` = tunnel instable, comportement connu |
| Refus de lancement iPhone | Lire la section « STABILITÉ DE LA SIGNATURE » du script : identité modifiée → re-confiance (§3) |
| « profile … expired » | Profils d'équipe personnelle : durée de vie **7 jours** → relancer `all` (un nouveau profil est généré automatiquement) |
| « Multiple commands produce …/iWorkout.app/iWorkout » | Ne jamais passer la cible watch en `application.watchapp2` sous Xcode 27.3 (binaire stub SDK, reproduit ce jour) |
| « Undefined symbol: iWorkoutShared.* » au link | État incrémental corrompu d'une DerivedData : supprimer **la** DerivedData réellement utilisée par le build qui échoue (`.deploy-derived` pour les scripts) et reconstruire ; ne pas toucher au pbxproj |
| Échec de signature « does not support the WeatherKit capability » | Ne pas ajouter l'entitlement WeatherKit en équipe gratuite (impossible, erreur directe Xcode) |

## 6. Conditions de résolution définitive (au-delà de l'équipe gratuite)

Avec un **compte Apple Developer payant** :

1. Créer/corriger l'App ID de l'app watch (capacité **WatchKit**) → profil de
   plateforme **watchOS** → installation fraîche depuis l'app Watch + confiance
   durable (profils 1 an).
2. Activer l'entitlement **WeatherKit** sur l'App ID (500 000 appels/mois inclus
   dans l'adhésion) → météo live fonctionnelle.
3. Lever les quotas d'équipe personnelle (10 App IDs, 3 apps/appareil, 7 jours).

Jusque-là, la procédure §2 reste la voie de référence, avec le cycle hebdomadaire
de re-signature documenté.

## 7. Reproductibilité (contrôle après toute modification de `project.yml`)

1. `rm -rf .deploy-derived-fresh` puis build complet dans cette DerivedData neuve
   (fait ce jour : BUILD SUCCEEDED iOS + watchOS, TESTS-BUILDS.md §3).
2. `./scripts/deploy-devices.sh all` sur les appareils physiques.
3. Tests : `bash scripts/run-host-tests.sh` (219 tests) + suite simulateur
   (TESTS-BUILDS.md §2).
