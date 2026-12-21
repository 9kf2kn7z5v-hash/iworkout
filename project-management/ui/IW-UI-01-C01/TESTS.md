# Tests et vérifications (IW-UI-01-C01)

## 1. Tests hôte (logique métier partagée)

Commande : `bash scripts/run-host-tests.sh`

Résultat final : **271 tests / 52 suites — tous verts** (259 existants
conservés + 12 nouveaux). Les fixtures sont compilées avec `-DDEBUG` dans le
script pour être testables sur hôte.

| Suite | Tests | Vérifie |
|---|---|---|
| Préparation des séries de graphique | 7 | décimation < 1000 points, série courte intacte, **statistiques sur la source complète avant décimation** (cas clé P0), série vide sans stats, interpolation de distance (entre/avant/après), distance indisponible, profil altimétrique |
| Fixtures de vérification | 4 | semis déterministe (5 séances, identifiants fixes), idempotence, **allures dans une plage réaliste et cohérentes avec distance/durée** (correction P0-A), fixture activité Santé (tracé, FC, allure ±5 %) |
| Formats (ajout) | 1 | graduation d'axe allure `M'SS"/km` métrique, `M'SS"/mi` impérial, cas 0'59" |

## 2. Suite XCUITest de captures (`iWorkoutUITests`)

Fichier : `Tests/iWorkoutUITests/ScreensUITests.swift`. Chaque test lance l'app
en mode vérification (`--demo-screen <écran>` + `--demo-sessions seed`), atteint
l'écran sans intervention manuelle et sauvegarde des PNG dans le conteneur de
l'app, récupérables sur l'hôte.

### Environnement Xcode 27 (constaté cette mission)

Le bundle de tests UI est **compilé pour la plateforme du simulateur** et
s'exécute **dans le simulateur** (chemins de captures dans le conteneur de
l'app, SDK du simulateur sur la ligne de compilation). Conséquences gérées :

- pas de processus lançable depuis les tests (`Process` indisponible) ;
- la préférence système de taille des textes écrite via `defaults` dans le
  simulateur n'affecte pas l'app (vérifié : écriture confirmée par lecture,
  capture identique après relance) → argument de vérification
  `--demo-large-text` (Debug uniquement) à la place.

### Tests de la mission (6 nouveaux, 13 au total)

| Test | Écran | Captures |
|---|---|---|
| `test_08_detail_sections` | Détail : navigation rapide par puces vers chaque section | `detail_section_performance`, `detail_section_cardio`, `detail_section_parcours`, `detail_section_meteo`, `detail_section_recuperation` |
| `test_09_health_detail` | Détail de l'activité Santé importée (3e carte, fixture Debug) | `health_detail_top`, `health_detail_stats`, `health_detail_bottom` |
| `test_10_comparison` | Comparaison de deux séances (bouton « Comparer ») | `comparison` |
| `test_11_stats_bottom` | Bas des statistiques (charge, indicateurs physiologiques en dernier) | `stats_bottom` |
| `test_12_imperial` | Bascule Impérial dans Réglages, vérification accueil + activités, retour Métrique | `home_imperial`, `activities_imperial` |
| `test_13_large_text` | Textes dynamiques agrandis (XXXL) sur accueil + activités | `home_largetext`, `activities_largetext` |

Les 7 tests existants (accueil, activités, détail complet/partiel,
statistiques, réglages, live) sont conservés sans modification de comportement.

### Résultat

- **Clair : 13/13 passés, 25 captures produites.**
- **Sombre : 13/13 passés, 25 captures produites.**
- Commande :

```
xcodebuild -project iWorkout.xcodeproj -scheme iWorkout \
  -destination "platform=iOS Simulator,name=iPhone 17" \
  -derivedDataPath .deploy-derived test -only-testing:iWorkoutUITests
```

Apparence pilotée comme dans IW-UI-01 (fichier pilote lu par la suite, argument
`--demo-appearance` transmis au lancement).

## 3. Builds de contrôle

| Build | Résultat |
|---|---|
| App iOS, simulateur iPhone 17 (Debug, Swift 6 strict) | BUILD SUCCEEDED |
| Cible watchOS (destinataire générique, module partagé désormais porteur des fixtures) | BUILD SUCCEEDED |

## 4. Limites

- Le rendu réel sur appareil physique (HealthKit autorisé, cartes MapKit) n'est
  pas couvert par le simulateur ; les états « non disponible » sont captés et
  conformes (aucune valeur inventée).
- La préférence système de taille des textes n'est pas pilotable en headless :
  la vérification XXXL passe par l'argument de vérification (éléments
  dynamiques uniquement — typographie de contenu à tailles fixes par charte).
