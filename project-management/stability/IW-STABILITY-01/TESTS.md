# IW-STABILITY-01 — Tests

## 1. Tests ajoutés (exigence §1 : reproduire exactement le crash avant correction)

| Test | Fichier | Objectif | Résultat AVANT correction (iPhone) | Résultat APRÈS correction (iPhone) |
|---|---|---|---|---|
| `test_15_detail_open_stability` | `Tests/iWorkoutUITests/ScreensUITests.swift` | 10 ouvertures successives du même détail (mode démo), retour à la liste entre chaque ; échec si crash | **ÉCHEC** : « `fr.***.iworkout crashed` » (22 s) — rapport `crashes/iWorkout-2026-12-20-192735.ips`, mécanisme identique aux 4 crashes utilisateur | **PASS** (TEST SUCCEEDED, 67 s) |
| `test_16_real_sessions_open` | idem | Jusqu'à 20 séances réelles différentes (mode réel, sans fixture) ouvertes une par une ; échec si crash | non exécuté avant correction (le premier push crashait tout) | **PASS** : 10 séances réelles ouvertes sans crash (historique réel de l'appareil = 10 entrées) |

Le crash est reproduit **sur l'appareil physique, en conditions réelles
d'installation**, avec le même binaire que celui installé par l'utilisateur
(UUID Mach-O identiques) — pas en simulateur (qui ne reproduit pas le
débordement de pile ; voir ANALYSE-CRASH.md §5).

### Ajustements de harness sur `test_16` (aucun lien avec le produit)

Deux échecs successifs de `test_16` ont été diagnostiqués par dumps de
hiérarchie d'accessibilité (app vivante, aucun rapport de crash dans les
deux cas) et corrigés côté automate uniquement :

1. **Tap sous la tab bar** : la 5e carte réelle était partiellement visible
   mais son point de tap (centre) tombait dans la zone tab bar → le tap
   basculait sur l'onglet Accueil au lieu d'ouvrir le détail. Correction :
   defiler la carte entièrement hors de la zone tab bar avant le tap.
2. **Deuxième vue de détail** : la 5e entrée réelle n'est pas une course
   mais un renforcement musculaire importé Santé (Apple Watch) qui ouvre
   `HealthWorkoutDetailIOSView` — vue dédiée sans identifiants `card-*`.
   Le détail s'ouvrait correctement (bouton retour + contenu rendus,
   prouvé par dump). Correction : le signal d'ouverture retenu est le
   **bouton retour de navigation**, commun aux deux vues de détail dès que
   le push est complet.
3. **Lenteur transitoire post-redémarrage (mode Debug)** : juste après le
   redémarrage de l'iPhone, l'ouverture de la 6e séance réelle (import
   Santé, ~1 Mo de données) n'a pas rendu son détail sous 16 s — sans
   crash (aucun rapport, app vivante) ; 15 min plus tard, la même séance
   s'ouvre en moins de 5 s (preuve par diagnostic). Fenêtre d'attente
   portée à 30 s pour couvrir le démarrage à froid en mode Debug.

Conséquence utile pour les missions futures : toute recette « ouvrir N
séances » sur historique réel doit distinguer les séances de course des
autres types d'entraînement Santé (vue de détail différente).

## 2. Régression — tests existants

| Suite | Cible | Résultat |
|---|---|---|
| Tests hôte (miroir macOS, `scripts/run-host-tests.sh`) | iWorkoutShared | **294 tests / 53 suites verts** (baseline C02 : 294/53 — inchangé) |
| Compile Swift 6 strict (`scripts/compile-check.sh`) | framework iOS+watchOS, app iOS, extension watch | **OK** |
| Suite UI complète (test_01…test_16) sur iPhone physique | tous les écrans + 15 cartes + séances réelles | voir VALIDATION.md §2 |

## 3. Vérifications de build

- Build iOS appareil (Debug, signature automatique, Swift 6 strict) : OK
  (`.deploy-derived-device`, utilisé pour toutes les validations physiques).
- Build watchOS : non re-bâti dans cette mission (aucune modification du
  périmètre Watch) ; le dernier build watchOS connu est OK (C03/C02).
  → À re-bâtir avant archivage final (voir VALIDATION.md §4).

## 4. Preuves conservées

- Logs locaux (hors archive) : `.stability-prefix-test2.log` (reproduction
  avant correction), `.stability-postfix-test15.log` (passage après
  correction), `.stability-device-fullsuite.log` (suite complète appareil,
  15/16 avant ajustements de harness), `.stability-postfix-test16c.log`
  (test_16 final PASS), `.stability-diag-session5b.log` (diagnostic dump de
  hiérarchie), `.stability-host-tests.log` (tests hôte),
  `.stability-update{1,2,3}.log` (mises à jour sur place),
  `.stability-deploy-build2.log` (build canonique + stabilité signature).
- Rapports de crash bruts : `crashes/*.ips` (dossier local de mission,
  **exclus de l'archive** — hors liste blanche de revue ; leur contenu est
  synthétisé de façon anonymisée dans ANALYSE-CRASH.md).
