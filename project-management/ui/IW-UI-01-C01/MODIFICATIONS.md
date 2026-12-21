# Modifications (IW-UI-01-C01)

Référence : HEAD `0cf4260` (mission IW-UI-01). Aucun commit n'est exigé par la
mission ; le travail est dans l'arborescence (diff à examiner avant tout
commit ultérieur). Les 2 fichiers `.xcscheme` modifiés localement avant la
mission (modifications utilisateur préexistantes) sont laissés tels quels.
Aucune modification de la configuration de signature ; refonte Watch non
commencée.

## 1. Nouveaux fichiers

| Fichier | Rôle |
|---|---|
| `Shared/Metrics/ChartSeries.swift` | Préparation des séries de graphique, testable sur hôte : `ChartSeriesStats` (min/moyenne/max sur les données sources complètes, avant décimation), `ChartSeriesPoint`, `SessionChartData.build` (décimation < 1000 points, profil altimétrique) et `KMLookup` (interpolation de distance cumulée) — déplacés depuis `iOS/SynchronizedChartsView.swift` |
| `Tests/iWorkoutSharedTests/ChartSeriesTests.swift` | 7 tests : décimation, série courte intacte, statistiques sur la source complète (cas clé), série vide, interpolation de distance, distance indisponible, profil altimétrique |
| `Tests/iWorkoutSharedTests/DemoFixturesTests.swift` | 4 tests (compilés sous `#if DEBUG`) : semis déterministe et idempotent, allures des fixtures dans une plage réaliste et cohérentes avec distance/durée, fixture activité Santé |

## 2. Fichiers déplacés

| Fichier | Modification |
|---|---|
| `iOS/DemoSessionSeeding.swift` → `Shared/Demo/DemoSessionSeeding.swift` | Passé dans le module partagé pour être testable sur hôte ; **entièrement compilé sous `#if DEBUG`** (absent des builds Release) ; API rendue publique ; conditions de lancement transmises en paramètres (lecture des arguments isolée du module) ; formules d'allure corrigées (voir CORRECTIONS.md) ; nouvelle fixture `make_health_workout` (activité Santé de vérification : tracé boucle ~40 min, FC ~158 bpm, allure cohérente, source « Apple Watch », décalée à -30 h pour apparaître en 3e position sans décaler les captures existantes) |

## 3. Fichiers modifiés (app iOS)

| Fichier | Modification |
|---|---|
| `iOS/SynchronizedChartsView.swift` | Structs de données retirés (désormais dans le module partagé) ; style de courbe commun paramétrable par formatteur de graduations d'axe ; axes adaptés par métrique (bpm/spm/W entiers, allure en min:s/km ou /mi) ; domaine Y sans zéro forcé (FC/cadence/puissance/allure) : variations lisibles sans déformation ; chips min/moyenne/max issues des statistiques sources, formatées dans l'unité de la métrique ; curseur sans tolérance fixe (point le plus proche sur l'axe courant) et conversion impériale faite une seule fois |
| `iOS/StatsDashboardView.swift` | Ordre imposé : période → synthèse → graphiques de progression → records → charge → indicateurs physiologiques (le VO2max n'est plus une grande carte en tête ; son indisponibilité reste compacte en fin d'écran) ; message vide conditionné aux séances réelles de la période (même source que la synthèse) ; libellés d'axe (km, h, bpm) ; évolution d'allure tracée et graduée dans l'unité du système ; évolution FC sans zéro forcé |
| `iOS/HomeView.swift` | Carte Dernière course en grille 2 × 2 à cellules plates (distance \| durée / allure \| FC moyenne) : plus de cartes imbriquées, icônes teintées charte, valeurs 22 pt |
| `iOS/ActivitiesView.swift` | Composition de carte imposée : miniature à gauche, distance en 22 pt semibold, nom et date en texte secondaire, durée/allure/FC moyennes lisibles (FC ajoutée), source discrète en pied de carte ; aucun libellé tronqué ; identifiant XCUITest `activity-card` conservé |
| `iOS/SessionDetailIOSView.swift` | Résumé principal (distance héro + durée/allure/FC moyenne) visible dès l'ouverture, avant tout le reste ; carte du parcours juste après ; tab bar masquée (`.toolbar(.hidden, for: .tabBar)`) avec retour natif conservé ; navigation rapide par puces Performance / Cardio / Parcours / Météo / Récupération (ancres + défilement animé) ; `SessionSummaryCard` renommée « Toutes les métriques » (grille 3 × 3) : les 4 valeurs du résumé principal ne sont plus dupliquées, aucune autre métrique supprimée |
| `iOS/HealthWorkoutDetailIOSView.swift` | Tab bar masquée sur le détail importé (retour natif conservé) |
| `iOS/SessionComparisonView.swift` | Tab bar masquée sur l'écran de comparaison (retour natif conservé) |
| `iOS/PhoneAppModel.swift` | Appel du semis de vérification entouré de `#if DEBUG` avec conditions explicites ; `seed_demo_live_snapshot` et la nouvelle injection de l'activité Santé de vérification compilés uniquement en Debug |
| `iOS/iWorkoutApp.swift` | Racine factorisée : apparence forcée, textes agrandis et injections de mode démonstration uniquement en Debug ; synchro ignorée en mode vérification (inchangé) |
| `iOS/LaunchArguments.swift` | Nouvel argument `--demo-large-text` (taille dynamique XXXL sur les éléments dynamiques, mode vérification uniquement) — le réglage système de taille des textes n'est pas pilotable en simulateur headless (vérifié : écriture de la préférence confirmée, aucun effet sur l'app) |

## 4. Fichiers modifiés (tests et scripts)

| Fichier | Modification |
|---|---|
| `Tests/iWorkoutSharedTests/FormattersTests.swift` | +1 test : graduation d'axe allure (métrique et impérial, cas 0'59") |
| `Tests/iWorkoutUITests/ScreensUITests.swift` | +6 tests (voir TESTS.md) : sections du détail par puces, détail Santé importé (3e carte), comparaison, bas des statistiques, unités impériales bout-en-bout, textes agrandis ; helpers associés |
| `scripts/run-host-tests.sh` | Compilation du module partagé et des tests avec `-DDEBUG` (fixtures testables sur hôte) + inclusion de `Shared/Demo` dans les sources |
| `iWorkout.xcodeproj/project.pbxproj` | Régénération XcodeGen (déplacement du fichier de fixtures vers la cible partagée, ajout de `ChartSeries.swift`) ; diff minimal, `project.yml` inchangé (les cibles globent déjà les dossiers `Shared` et `iOS`) ; les 2 `.xcscheme` modifiés localement avant la mission sont préservés byte-à-byte |

## 5. Décisions techniques notables

- **Logique de séries dans le module partagé** : la décimation et les
  statistiques ne dépendent que de types partagés ; les déplacer rend
  l'incohérence « stats calculées sur le sous-ensemble décimé » testable sur
  hôte, ce qu'on ne pouvait pas faire depuis la vue SwiftUI.
- **Isolation stricte du mode démonstration** : triple condition (build Debug
  + argument de lancement + code sous `#if DEBUG`) ; en Release, les fixtures
  n'existent pas dans le binaire.
- **Textes agrandis** : l'argument de vérification force `.dynamicTypeSize` au
  niveau racine (Debug uniquement) car la préférence système du simulateur
  headless n'affecte pas l'app (preuve en TESTS.md) ; la typographie de contenu
  de l'app est à tailles fixes par charte, seuls les éléments dynamiques
  (titres, onglets, contrôles) suivent la taille.
- **Fixture Santé datée à -30 h** : entre la séance partielle (-26 h) et la
  séance de -6 j, pour apparaître en 3e position de la liste sans décaler les
  positions attendues par les tests existants.
