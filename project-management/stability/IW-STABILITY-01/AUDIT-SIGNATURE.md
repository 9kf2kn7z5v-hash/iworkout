# IW-STABILITY-01 — Audit signature et approbation développeur (P1)

Date : 20 décembre 2026. Appareil : iPhone 16 Pro (UDID masqué), iPhone OS 27.4.
Xcode 27.3, équipe personnelle gratuite. Identifiants masqués par convention de
revue (team IDs, UDID, préfixe de bundle, empreintes partielles, adresse du
compte Apple).

## 1. Question posée

Malgré la corrective IW-01-C02 (commit `60f2c52`, livrative
`corrective-02/IW-01-C02-APPROBATION-DEVELOPPEUR.md`), une nouvelle demande
d'approbation du développeur est apparue sur l'iPhone après l'installation du
build du 20/12 à ~19:12 (le build qui crashait au P0). Pourquoi la confiance a
t-elle été perdue ?

## 2. Chaîne de signature comparée (exigences §2)

Empreintes extraites avec l'outil existant `scripts/signing-fingerprint.py`
(certificat lu dans la signature code du binaire, pas dans le profil) :

| Élément | Build « trusté » (15:13, état `.deploy-signing-state/ios.txt`) | Build incriminé (19:12, installé puis crashé) | Verdict |
|---|---|---|---|
| Certificat (SHA-1 partiel) | `6DEB…59A9` (certificat B, créé 15/12, expire déc. 2027) | `6DEB…59A9` | **identique** |
| Série certificat | identique | identique | **identique** |
| Team ID | celui de `DEVELOPMENT_TEAM` (project.yml) | idem | **identique** |
| Bundle ID | `fr.***.iworkout` | idem | **identique** |
| Profil (UUID) | `805d2d84-…deb82ec` | idem | **identique** |
| Profil (créé / expire) | 15/12 14:29 / 22/12 14:29 | idem (non expiré à 19:12) | **identique** |
| Entitlements profil | healthkit, get-task-allow, plateforme `[iOS, xrOS, visionOS]` | idem | **identiques** |
| CDHash | `07bec704…` | `17484f8d…` | différent — **sans effet sur la confiance** (C02 §C2 : binaire relinké) |

**Conclusion §2 : aucune variation d'identité de signature.** Conformément au
rappel du mandat, le changement de CDHash seul n'est pas une preuve de
changement d'identité — ici, l'identité (certificat + team + bundle + profil)
est strictement inchangée.

## 3. État de la keychain et des profils (exigence §2)

- `security find-identity -v -p codesigning` : **exactement 2** certificats
  « Apple Development » valides (A ~avril 2026 `2AE9…4F66` ; B 15/12
  `6DEB…59A9`) — **aucun certificat n'a été régénéré** entre 15:13 et 19:12.
  La piste « régénération automatique du certificat » est **réfutée**.
- Profils locaux (`~/Library/Developer/Xcode/UserData/Provisioning Profiles/`) :
  tous les profils iWorkout datent du 15/12 (durée de vie 7 jours) ; aucun
  renouvellement avant l'expiration du 22/12. Le seul profil créé le 20/12
  (`a74e57cf-…`, 13:08) appartient au projet témoin RefWatch (bundle distinct,
  watchOS) — sans effet sur l'app iPhone.
- Aucune opération de compte/équipe observée (mêmes team et mêmes certificats).

## 4. Mode d'installation — le fait discriminant

L'installation du 19:12 n'était **pas** passée par `./scripts/deploy-devices.sh`
(ce script build dans `.deploy-derived` ; le build installé correspond à
`.deploy-derived-device`, bâti à 19:11 par une invocation ad hoc d'xcodebuild
hors script — aucun script du dépôt ne référence ce chemin).

Faits mesurés sur les conteneurs d'application (UUID du bundle, lus dans les
rapports de crash et les chemins de processus) :

| Événement | Conteneur du bundle iPhone | Commentaire |
|---|---|---|
| Crash utilisateur 19:16 | `5F2ED8C7-…` | build 19:12 |
| Crash utilisateur 19:24 | `5F2ED8C7-…` | même installation |
| Installation `xcodebuild test` 19:27 (agent) | `86C2933A-…` (nouveau) | remplacement du bundle par l'installateur Xcode |
| Lancement sous test 19:27 | OK (l'app s'est lancée puis a crashé au détail) | **aucune demande de confiance** malgré le nouveau bundle |
| 7 installations cumulées 19:27→19:56 (xcodebuild ×3, devicectl ×4) + 1 redémarrage | UUID nouveau à chaque installation (`…01B98643`, `…A2D9E219`, `…29CD7601`, `…E36E0417`) | **les deux installateurs se comportent identiquement** |
| Données locales après ces 7 installations + redémarrage | fichiers du cache de séances horodatés 19:15/19:16 **encore présents à 19:57** (vérification directe de l'arborescence du conteneur de données) | **les données survivent à chaque mise à jour** (migration du contenu par le système) |

Interprétation (comportement mesuré sur cet iPhone, iOS 27.4 beta) :
- Chaque installation (quel que soit l'installateur) remplace le bundle avec
  un nouvel UUID et migre les données existantes : l'historique local, les
  réglages et la confiance sont conservés — aucune re-demande de confiance
  lors des 7 mises à jour successives (DIRECT).
- La re-confiance n'est donc déclenchée que lorsque **plus aucune app de
  l'identité n'est installée** (suppression de l'app ou éviction), pas par
  le simple remplacement du bundle.
- Par élimination, la demande de confiance de 19:12 implique que **l'app
  n'était plus présente sur l'iPhone au moment de l'installation** (suppression
  de l'icône, éviction, ou installation interrompue auparavant) : sur iOS,
  quand plus aucune app de l'identité n'est installée, l'entrée
  « Faire confiance au développeur » disparaît des Réglages et la prochaine
  installation fraîche la re-déclenche. C'est un comportement **inhérent à
  iOS**, indépendant de la stabilité de notre chaîne de signature.
  (Niveau de preuve : INFERRED pour la disparition de l'app entre 15:13 et
  19:12 — non observable a posteriori ; tout le reste est DIRECT.)

## 5. Distinction limitations inhérentes / anomalies de procédure (exigence §2)

**Limitations inhérentes au compte gratuit** (confirmées, non évitables) :
- Profils 7 jours (re-signature hebdomadaire ; renouvellement attendu 22/12 —
  comportement de la confiance à observer, C02 §C6).
- Certificat 1 an ; chaque nouveau certificat = re-confiance.
- Confiance liée à la présence d'au moins une app de l'identité sur l'appareil :
  toute suppression de l'app (utilisateur ou système) suivie d'une
  réinstallation re-déclenche l'écran de confiance.
- Quota 3 apps signées par appareil (éviction possible d'une app de l'identité).
- Portail CI/P inaccessible : aucune correction manuelle des App IDs.

**Anomalies introduites par notre procédure de déploiement : AUCUNE identifiée.**
- Aucun script ne désinstalle (vérifié à la lecture de `deploy-devices.sh` :
  zéro occurrence d'uninstall ; `note_install_mode` journalise explicitement
  « mise à jour sur place » vs « installation fraîche »).
- Re-signature par outil tiers éliminée (C02 K3 : identité exacte reprise du
  bundle Xcode dans `post-process-ios-app.py`).
- Verrou anti-concurrence en place (C02 K5).
- L'événement de 19:12 provient d'une installation **hors script** (ad hoc)
  alors que l'app était vraisemblablement absente — ce n'est pas un défaut de
  la procédure, mais un cas d'usage qu'elle doit maintenant **signaler**.

## 6. Mesures de durcissement (dans le périmètre)

1. **Toute installation sur l'iPhone passe par `./scripts/deploy-devices.sh`**
   (devicectl, sur place). Lire la ligne « Mise à jour sur place » /
   « Installation fraîche » : en mode « fraîche », prévoir UNE re-confiance
   puis vérifier le build suivant (« stable »).
2. Ne jamais supprimer l'app de l'écran d'accueil en cours d'itération
   (sinon accepter une re-confiance unique).
3. Suppression du certificat A inutilisé (action utilisateur, en attente
   depuis C02 §6 A1) pour éliminer définitivement l'ambiguïté de choix
   d'identité.
4. Observer le 22/12 : renouvellement des profils à certificat inchangé —
   consigner si la confiance survit (complète C02 §C6).
5. Interdictions respectées : aucun certificat généré, aucun certificat
   révoqué/supprimé, aucune désinstallation, aucune donnée effacée, aucun
   contournement de mécanisme Apple.

## 7. Questions de diagnostic (retour utilisateur requis)

Pour clore la piste INFERRED (§4) :
1. Entre ~15:15 et ~19:12 le 20/12, l'app iWorkout a-t-elle été supprimée de
   l'écran d'accueil (ou réinstallée via Xcode ⌘R / autre outil) ?
2. Une mise à jour iOS a-t-elle été installée sur l'iPhone sur cette fenêtre ?
3. Quel moyen a servi à installer le build de 19:12 (Xcode ⌘R, script, autre) ?
