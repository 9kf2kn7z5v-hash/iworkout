# IW-01-C02 — Approbation développeur récurrente

Date : 20 décembre 2026. Appareils : iPhone 16 Pro (iOS 27.4) + Apple Watch Series 7
(jumelée). Xcode 27.3, équipe personnelle gratuite. Identifiants masqués par
convention de revue (team IDs, UDID, préfixe de bundle, empreintes partielles).

Note d'arbitrage (20/12) : le mandat « approbation développeur » est identifié
**IW-01-C02** ; l'ID **IW-01-C01** est réservé au mandat crash Watch /
installation bloquée à 99 % / historique (dossier `missions/iw-01-c01/`,
livrables `corrective-01/`). Rapports, checklists et archives séparés.

Mandat : ne plus demander d'approbation manuelle systématique à chaque mise à
jour. Vérifier la stabilité du certificat / Team ID / bundle identifiers entre
deux builds, l'absence de désinstallation avant réinstallation, les mises à jour
sur place, l'absence de régénération inutile des profils et certificats, tester
trois déploiements successifs, documenter les limites du compte gratuit.

## 1. Question posée

L'utilisateur doit régulièrement re-confier le développeur sur l'iPhone. La
procédure existante (PROCEDURE-INSTALLATION §3) affirmait que « la signature
automatique d'une équipe personnelle change à chaque build » et imposait une
re-confiance après chaque build. Cette corrective teste cette affirmation.

## 2. Constats vérifiés

### C1 — État du signature au 20/12 (DIRECT)

| Élément | Valeur |
|---|---|
| Certificats « Apple Development » valides dans la keychain | **2** (même compte, même team) |
| Certificat A | SHA-1 `2AE90C…4F66`, expire avril 2027 (créé ~avril 2026) |
| Certificat B | SHA-1 `6DEB6E…59A9`, expire décembre 2027 (**créé le 15/12**) |
| Certificat utilisé par Xcode | **B** (le plus récent), lu dans la signature code des bundles |
| Profils locaux | 6, tous expirant le **22/12/2026** (durée de vie 7 jours) |
| Team ID | stable (celui de `DEVELOPMENT_TEAM` dans project.yml) |
| Bundle IDs | stables : app iOS, app watch, framework partagé, tests |

Le profil embarqué peut contenir **plusieurs** certificats (ici les deux) :
c'est pourquoi l'empreinte de référence est lue dans la signature du binaire
(blob PKCS#7), pas dans le profil.

### C2 — Stabilité entre deux builds (DIRECT — exigence E1)

Nouvel outil `scripts/signing-fingerprint.py` : extrait d'un bundle l'identité
réelle de signature (SHA-1 + série du certificat de développement), le Team ID,
le CDHash, le bundle ID et l'UUID/expiration du profil embarqué.

| Comparaison | Certificat | Team | Bundle IDs | Profils (UUID) | Verdict script |
|---|---|---|---|---|---|
| Build #1 → Build #2 (incrémental) | identique (B) | identique | identiques | identiques | « Signature ios stable » + « Signature watch stable » |

Le CDHash évolue entre builds (binaire relinké) sans effet sur la confiance.

### C3 — Aucune désinstallation, mises à jour sur place (DIRECT — E2/E3)

- `grep -rn uninstall scripts/` : **zéro occurrence** (aucun script ne supprime
  l'app avant réinstallation).
- `devicectl device install app` avec le même bundle ID = **remplacement sur
  place** : conteneur de données et confiance existantes conservés (vérifié sur
  appareil : séquences de base de données incrémentées, 3248 puis 1280 côté
  montre, apps présentes avant/après).
- Le script logge désormais explicitement « Mise à jour sur place » ou
  « Installation fraîche » avant chaque installation (`note_install_mode`).

### C4 — Pas de régénération inutile (DIRECT — E4)

- `xcodegen generate` : déterministe, aucun effet sur la signature.
- `-allowProvisioningUpdates` : ne télécharge un nouveau profil que si le
  courant est absent/expiré ; ne régénère jamais le certificat. Entre les builds
  #1 et #2, les UUID de profils sont inchangés (aucune régénération).
- **Risque corrigé** : `post-process-ios-app.py` (conservé en attente du test
  H2) re-signait l'app hôte avec le *premier* certificat « Apple Development »
  valide trouvé — choix arbitraire parmi les deux certificats, potentiellement
  différent de celui d'Xcode → changement d'identité → re-confiance. Il reprend
  désormais l'identité exacte du bundle signé par Xcode (test unitaire OK).
- Règle d'usage associée : ne jamais supprimer manuellement un certificat
  « Apple Development » dans Xcode (Comptes) ni changer d'équipe/compte —
  chaque opération force Xcode à créer une nouvelle identité.

### C5 — Trois déploiements successifs (DIRECT — E5)

Protocole : `./scripts/deploy-devices.sh all` × 3 (build complet + installation
+ lancement sur les deux appareils). Lancement CLI réussi = preuve que le
profil est trusté (avant la confiance du 20/12, ce même lancement était refusé
: « profile has not been explicitly trusted by the user »).

| Déploiement | Signature | Installation iPhone | Installation montre | Lancement iOS | Lancement watch |
|---|---|---|---|---|---|
| #1 | stable (référence) | sur place | sur place | **OK** (PID confirmé) | **OK** (PID confirmé) |
| #2 | stable | sur place | sur place | **OK** (PID confirmé) | **OK** |
| #3 | stable | sur place | sur place | **OK** | **OK** |

**Aucune re-approbation n'a été demandée entre les trois déploiements.**

Limite de preuve (arbitrage 20/12) : ces builds contenaient les modifications
en cours de la corrective C01 (crash) — les fenêtres de compilation se
chevauchaient. Ils constituent une validation **provisoire** du comportement de
confiance, pas une validation finale isolée de C02. **À refaire après
stabilisation de C01** : trois déploiements successifs sur une même révision
applicative identifiée (commit), sans compilation concurrente (verrou ajouté,
§7).

### C6 — Cause racine de l'approbation récurrente

La re-confiance n'est **pas** liée à chaque build : elle est déclenchée par un
**changement d'état de signature** — ici, la création du certificat B le 15/12
(+ nouveaux profils) a invalidé l'ancienne confiance ; après la re-confiance
utilisateur du 20/12, trois cycles build/réinstallation complets n'ont rien
déclenché de nouveau. L'affirmation « change à chaque build » de la procédure
initiale était une sur-généralisation.

À trancher au prochain renouvellement de profils (22/12) : un nouveau profil
avec le **même certificat** exige-t-il une re-confiance ? Si oui, c'est une
limitation inhérente au compte gratuit (cycle hebdomadaire) ; si non, la
confiance ne se perd qu'au changement de certificat. Le check de stabilité du
script distinguera les deux cas (« Nouveau profil… certificat inchangé » vs
« Identité de signature modifiée → re-confiance REQUISE »).

## 3. Correctifs apportés

| # | Fichier | Changement |
|---|---|---|
| K1 | `scripts/signing-fingerprint.py` (nouveau) | Empreinte de signature d'un bundle : certificat réel (SHA-1/série) lu de la signature code (thin + fat Mach-O, superblob classique et layout Xcode 26+), Team ID, CDHash, bundle ID, profil embarqué |
| K2 | `scripts/deploy-devices.sh` | `check_signing_stability()` : comparaison à l'empreinte du build précédent (état dans `.deploy-signing-state/`, hors Git) + avertissement explicite si re-confiance requise ; `note_install_mode()` : log « mise à jour sur place » / « installation fraîche » ; en-tête clarifié (aucune désinstallation) |
| K3 | `scripts/post-process-ios-app.py` | Re-signature avec l'identité exacte d'Xcode (et non un certificat arbitraire) |
| K4 | `.gitignore` | `.deploy-signing-state/` + `.deploy-lock/` ignorés |
| K5 | `scripts/deploy-devices.sh` | Verrou anti-concurrence (`.deploy-lock/`, mkdir atomique, reprise de verrou stale > 2 h) : un seul build/déploiement à la fois sur le working tree |

Aucune source applicative modifiée ; aucun bundle ID, team ou type de produit
changé.

## 4. Limitations inhérentes au compte gratuit (E6)

| # | Limite | Conséquence opérationnelle |
|---|---|---|
| L1 | Profils de provisioning : durée de vie **7 jours** | Re-signature obligatoire au moins 1×/semaine (le script avertit < 3 jours et génère le nouveau profil automatiquement) |
| L2 | Certificat de développement : validité **1 an**, régénéré par Xcode en cas de suppression/expiration/opérations de compte | Chaque nouveau certificat = **re-confiance développeur** sur l'iPhone (Réglages → Général → VPN et gestion des appareils) |
| L3 | Portail Certificates, Identifiers & Profiles inaccessible | Impossible de corriger manuellement les App IDs (notamment l'App ID watch enregistré en plateforme iOS → installation FRAÎCHE depuis l'app Watch refusée, D1) |
| L4 | Quota 3 apps signées par appareil | iWorkout + compagnon watch comptent dans le quota |
| L5 | Entitlement WeatherKit indisponible | Météo live impossible (erreur directe Xcode, D7) |
| L6 | Résolution définitive | Compte payant : profils 1 an (confiance quasi durable), portail accessible, WeatherKit, quotas levés (PROCEDURE-INSTALLATION §6) |

## 5. Recommandations d'usage (pour ne plus se faire surprendre)

1. Ne jamais supprimer de certificat « Apple Development » dans Xcode (Comptes)
   ni changer de compte/équipe.
2. Au signal du script (« profil expire dans N jours »), relancer
   `./scripts/deploy-devices.sh all` avant l'expiration.
3. Si le check de stabilité annonce « Identité de signature modifiée » :
   effectuer **une seule** re-confiance, puis vérifier que le build suivant
   affiche « stable ».
4. À observer le 22/12 (renouvellement des profils) : consigner si la confiance
   survit au nouveau profil avec certificat inchangé (complète la section C6).

## 6. Causes évitables de perte de confiance — identification et élimination

Détecter qu'une re-approbation sera nécessaire ne suffit pas : les causes
**évitablement** déclenchantes sont identifiées et traitées ici.

| # | Cause évitable | Statut | Traitement |
|---|---|---|---|
| A1 | **Deux certificats « Apple Development » valides** en keychain (A ~avril 2026, B 15/12) : toute bascule ou suppression (Xcode, outil tiers) change l'identité → re-confiance | Identifiée | Xcode signe de façon stable avec B (vérifié sur builds successifs). Action utilisateur recommandée (à valider par lui) : supprimer le certificat **A** inutilisé dans Xcode (Comptes) — B reste valide jusqu'en déc. 2027, aucune re-confiance immédiate, et l'ambiguïté disparaît définitivement. À ne faire qu'une fois C01 stabilisée, pour ne pas mélanger les changements d'état |
| A2 | **Compilations/déploiements concurrents** sur le même working tree (observé le 20/12 : chevauchement C01/C02) | Éliminée (script) | Verrou `.deploy-lock/` dans `deploy-devices.sh` (K5) ; règle ajoutée : ne jamais lancer xcodebuild en dehors du script pendant un déploiement |
| A3 | Re-signature par un outil avec une identité arbitraire (ancien `post-process-ios-app.py`) | Éliminée | K3 : reprise de l'identité exacte du bundle signé par Xcode |
| A4 | Suppression manuelle de certificats / changement de compte ou d'équipe | Documentée | Règle d'usage §5 point 1 ; le check de stabilité signale alors le changement au build suivant |

Causes **inhérentes** (non évitables en compte gratuit, documentées §4) :
renouvellement hebdomadaire des profils (L1) et expiration annuelle du
certificat (L2). Le comportement de la confiance au renouvellement de profil
(même certificat) reste à observer le 22/12 (§C6) ; si une re-confiance y est
nécessaire, c'est une limite inhérente au compte gratuit, levée par un compte
payant (L6).

## 7. Validation

- Builds : BUILD SUCCEEDED iOS + watchOS (logs c01-build1/2.log), signatures
  `codesign --verify --deep --strict` OK.
- 3 déploiements physiques réussis, 6/6 lancements confirmés (logs
  c01-deploy1/2/3.log), PIDs vérifiés sur les deux appareils — **statut
  provisoire** (contenaient les modifications en cours de C01, cf. §C5) ;
  validation finale à refaire sur une révision applicative identifiée après
  stabilisation de C01.
- Unitaires : `signing-fingerprint.py` sur les deux bundles (thin iOS + fat
  watch) ; `fetch_identity_hash` post-process (copie de bundle, layout natif
  préservé).
- Données de l'app : conservation structurelle garantie (aucun uninstall, même
  bundle ID) ; confirmation visuelle utilisateur attendue (historique séances
  intact après les 3 déploiements).

Note : livrative de corrective dans la mission IW-01 en cours ; la ligne
d'arrêt de mission n'est écrite que dans le rapport final de IW-01.
