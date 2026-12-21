# Tests et vérifications (IW-UI-01-C02)

## 1. Tests hôte (logique métier partagée)

Commande : `bash scripts/run-host-tests.sh`

Résultat final : **294 tests / 53 suites — tous verts** (271 existants
conservés + 23 nouveaux).

| Suite | Tests nouveaux | Vérifie |
|---|---|---|
| SampleSeriesMath et corrections IW-UI-01-C02 (nouvelle) | 14 | aplatissement des condensés (ponctuels triés, chevauchements écartés), compteurs d'intervalle placés en fin d'intervalle, réconciliation avec le total déclaré (cumulée conservée / incréments sommés / sans total), cadence dérivée (Δpas/Δt, pauses écartées), décimation (dernier point conservé, série courte intacte), nuit précédente (plus long avant la séance, hors fenêtre ignoré), segments rognés aux bornes de l'épisode, réveils (nombre + durée), distance effective (max déclarée/fin de série, sans série), altimétrie v2 (priorité HealthKit, repli GPS CoreLocation, profil GPS inchangé) |
| Importateur d'activités Santé | 2 | mapping riche complet (séries, pas, cadence dérivée, dénivelé HK, météo source, nom/commentaire), idempotence par UUID, champs absents → nil |
| Météo historique (archive Open-Meteo) | 2 | parsing API archive officielle (T°, ressenti, symbole WMO, provenance `.openMeteoArchive`, humidité/vent/rafales/pression/précipitations converties), variables absentes → nil (jamais un zéro fictif), URL archive vs repli forecast |
| Séance antérieure au schéma v2 | 1 | nouveaux champs optionnels nil après décodage v1 (dont `travelDirectionDegrees` optionnel) |
| Fixtures de vérification | 0 (adapté) | semis déterministe à 6 séances (course de référence ~13 km ajoutée) |

## 2. Suite XCUITest de captures (`iWorkoutUITests`)

Fichier : `Tests/iWorkoutUITests/ScreensUITests.swift`. Chaque test lance
l'app en mode vérification (`--demo-screen <écran>` + `--demo-sessions seed`),
atteint l'écran sans intervention manuelle et sauvegarde des PNG dans le
conteneur du simulateur, récupérables sur l'hôte.

### Test de la mission (1 nouveau, 14 au total)

| Test | Écran | Captures |
|---|---|---|
| `test_14_detail_cards_c02` | Détail de la course de référence ~13 km : capture de CHAQUE carte (15) par défilement sur identifiants `card-*`, puis cycle de coloration Uni → Allure → FC → Uni sur la carte Parcours | `c02_card_01_summary` … `c02_card_15_qualite` (15) + `c02_card_02b_parcours_allure`, `c02_card_02c_parcours_fc`, `c02_card_02d_parcours_uni` (3) |

Les 13 tests existants (accueil, activités, détail complet/partiel,
statistiques ×2, réglages, live, sections, détail Santé, comparaison,
impérial, textes agrandis) sont conservés sans modification de comportement.

### Résultat

- **Clair : 14/14 passés, 43 captures produites.**
- **Sombre : 14/14 passés, 43 captures produites.**
- Commande :

```
xcodebuild -project iWorkout.xcodeproj -scheme iWorkout \
  -destination "platform=iOS Simulator,name=iPhone 17" \
  -derivedDataPath .deploy-derived test -only-testing:iWorkoutUITests
```

Apparence pilotée par fichier pilote lu par la suite, argument
`--demo-appearance` transmis au lancement (mécanisme IW-UI-01 inchangé).

### Défaillances détectées par la suite et corrigées

1. Légende Parcours : bornes d'échelle affichées en mode Uni — corrigé
   (bornes uniquement en modes colorés).
2. Segmenté de coloration inopérant en mode vérification (`allowsHitTesting`
   posée sur toute la RoutePreview) — corrigé (restriction portée par la
   carte seule). Les deux corrections sont revalidées sur les captures
   finales.

## 3. Builds de contrôle

| Build | Résultat |
|---|---|
| Compile-check Swift 6 strict (framework iOS + watchOS, app iOS, extension watch) | OK |
| App iOS, simulateur iPhone 17 (Debug) | BUILD SUCCEEDED |

## 4. Limites

- Le rendu réel sur appareil physique (HealthKit autorisé, données de la
  course 13 km réelle, cartes MapKit) n'est pas couvert par le simulateur ;
  les fixtures reproduisent les cas limites documentés.
- Les nuits de sommeil ne sont pas observables en simulateur : les états
  « aucun épisode » et « fenêtre non fermée » sont captés et conformes ; la
  logique est couverte par les tests hôte.
