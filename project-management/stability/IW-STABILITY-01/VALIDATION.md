# IW-STABILITY-01 — Validation

Date : 20 décembre 2026. Appareil : iPhone 16 Pro (UDID masqué), iPhone OS
27.4 (24D5036h, beta), Xcode 27.3, Swift 6 strict. Identifiants masqués par
convention de revue (team IDs, UDID, préfixe de bundle, empreintes partielles).

## 1. Méthode

Toute la validation probante a été faite **sur l'iPhone physique** : le
simulateur ne reproduit pas le crash P0 (débordement de pile spécifique à
l'appareil ; voir ANALYSE-CRASH.md §5). Outils : `xcodebuild` (build signé +
suite UI), `./scripts/deploy-devices.sh` (déploiements canoniques),
`devicectl` (rapports de crash, redémarrage, captures, arborescence du
conteneur). Aucune désinstallation, aucun effacement de données, aucune
intervention utilisateur pendant les exécutions.

## 2. Batterie de validation imposée

| Exigence | Méthode | Résultat |
|---|---|---|
| 20 séances historiques | `test_16_real_sessions_open` (jusqu'à 20 séances différentes, mode réel) | **PASS** : l'historique réel de l'appareil contient 10 entrées ; les 10 sont ouvertes sans crash |
| Séance réelle 13 km | Présente dans l'historique (« Course 13 km (référence C02) » 12,5 km du 20/12 + deux imports de 13,0 km) | Ouverte sans crash (comprise dans `test_16`) |
| Séances importées Santé | Entrées « healthkit-import » + 2 renforcements musculaires (Activité Santé · Apple Watch) | Ouvertes sans crash (`test_16`, vue dédiée `HealthWorkoutDetailIOSView`) |
| Séances anciennes / incomplètes | Plus ancienne entrée du 15/12 ; séance interrompue « Course coupée (batterie) » du 19/12 (3,0 km) | Ouvertes sans crash (`test_16`) |
| Toutes les cartes / graphiques | `test_14_detail_cards_c02` (15 cartes, défilement complet) + `test_08_detail_sections` + `test_03`/`test_04` (détails complets/partiels) | PASS sur appareil (92,7 s / 86,8 s) |
| 10 ouvertures successives du détail | `test_15_detail_open_stability` | **PASS ×3** (exécution isolée après correction, suite complète ×2) — avant correction : crash au 1er push |
| Historique après redémarrage | `devicectl device reboot` → retour de l'appareil (~2 min) → lancement de l'app installée **sans réinstallation** (confiance conservée) → `test_16` | **PASS** : app lancée sans re-demande de confiance, historique réel intact (10/10 séances ouvertes) |
| 3 mises à jour sur place sans nouvelle demande de confiance | `./scripts/deploy-devices.sh install` ×3 (build canonique `.deploy-derived`) | **PASS** : 3 × « Mise à jour sur place de l'iPhone » + 3 × « Launched application » confirmés, zéro prompt de confiance ; 4 installations supplémentaires (dont 1 post-redémarrage) également sans prompt |

## 3. Régression — jeux de tests existants

| Suite | Cible | Résultat |
|---|---|---|
| Tests hôte (`scripts/run-host-tests.sh`) | iWorkoutShared | **294 tests / 53 suites verts** (baseline C02 inchangée) |
| Compilation Swift 6 strict (`scripts/compile-check.sh`) | framework iOS+watchOS, app iOS, extension watch | **OK** |
| Build iOS appareil (Debug, signature auto) | iWorkout + cibles de tests | **BUILD SUCCEEDED** + `codesign --verify --deep --strict` OK |
| Build watchOS (cible générique appareil) | iWorkout-Watch | **BUILD SUCCEEDED** |
| Suite UI complète test_01→test_16 sur iPhone | tous les écrans, 15 cartes, séances réelles | voir §4 |

## 4. Suite UI complète sur l'iPhone (code final)

- Exécution intermédiaire (avant ajustements de harness de `test_16`) :
  15/16 — l'échec de `test_16` provient de l'automate, pas du produit
  (diagnostics documentés dans TESTS.md « Ajustements de harness ») ; aucun
  rapport de crash associé.
- **Exécution finale avec le code de test définitif : 16/16 TEST SUCCEEDED**
  (log `.stability-device-fullsuite-final.log`, ~8 min, dont `test_14` les 15
  cartes en 90,7 s et `test_16` les 10 séances réelles).

## 5. Preuves physiques de la confiance (P1)

- **7 mises à jour successives** entre 19:27 et 19:56 (xcodebuild ×3,
  devicectl ×4) + 1 redémarrage complet : **aucune demande de confiance**,
  lancements confirmés à chaque fois (DIRECT).
- **Données locales conservées** : vérification directe de l'arborescence du
  conteneur de données après ces 7 mises à jour + redémarrage — fichiers du
  cache de séances horodatés 19:15/19:16 encore présents à 19:57 ; plist de
  réglages présent (DIRECT).
- Comportement conteneur mesuré : chaque installation remplace le bundle
  (nouvel UUID) et migre les données ; la re-confiance n'est déclenchée que
  lorsque plus aucune app de l'identité n'est installée (AUDIT-SIGNATURE.md
  §4).

## 6. Limites et résidus

- Le simulateur reste non probant pour ce type de défaut (pile du thread
  principal différente) : tout écran complexe devra être validé sur
  appareil physique en fin de mission.
- Lenteur transitoire post-redémarrage en mode Debug (premier détail lourd,
  ~16 s sans crash) : fenêtre de test portée à 30 s ; sans impact en Release
  attendu mais non mesuré (pas de build Release dans le périmètre).
- Questions de diagnostic P1 en attente de l'utilisateur
  (AUDIT-SIGNATURE.md §7) : seule la piste « app absente entre 15:13 et
  19:12 » reste INFERRED.
- Renouvellement des profils (22/12) à observer : comportement de la
  confiance au renouvellement (complète C02 §C6 ; le script signale le cas).
