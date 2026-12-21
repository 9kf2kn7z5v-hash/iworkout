# Tests (IW-UI-01-C04)

## Baseline (avant modification)

- Compile iOS + watchOS (Swift 6 strict) : OK.
- Tests hôte : 294/294 verts (52 suites).

## Tests hôte (après modification)

**314/314 verts (55 suites)** via `scripts/run-host-tests.sh`.

Nouveaux tests :

| Fichier | Tests | Couvre |
|---|---|---|
| `SampleSeriesMathTests` | +5 | Cadence fenêtrée : série condensée sans pic (90 spm constants sur 3 échantillons espacés), pause → interruption de courbe, recule du compteur normalisé, fenêtre finale incomplète sans échantillon, **compteur non nul à T0 rebasé (aucun pic dans la 1re fenêtre)** |
| `ArchiveWeatherServiceTests` | +3 | Complétion champ par champ : jamais d'écrasement + provenance conservée + datation ; code « unknown » remplacé ; détection des champs manquants (anti re-requête) |
| `MetricChartSeriesTests` (nouveau) | +7 | Préparation des points (temps écoulé + km), segments continus (rupture au-delà du seuil 90 s / 0,2 km), points sans km écartés en mode distance, abscisse selon l'axe, **seuil de rupture adaptatif : pas d'échantillonnage > seuil fixe sans rupture fausse, trou réel toujours rompu** |
| `SessionAnalysisFingerprintTests` (nouveau) | +5 | Empreinte SHA-256 de la séance source du sidecar d'analyse : stable après aller-retour encodage/décodage, changée par un décalage temporel (re-seed) ou un enrichissement d'échantillons ; sidecar sans empreinte jamais à jour ; empreinte correspondante conservée |

Tests existants maintenus verts, dont :
- importateur HealthKit : cadence dérivée cohérente (900 pas / 10 min →
  90 spm), statistiques de puissance réelles, idempotence, champs vides
  jamais inventés ;
- temps standards plafonnés à la distance totale réelle ;
- dénivelé : priorité métadonnées HealthKit sur l'estimation GPS.

## Compilation

- `scripts/compile-check.sh` (swiftc direct, Swift 6 strict) : framework
  partagé iOS + watchOS, app iOS, extension watchOS — exit 0.
- Build Xcode (scheme `iWorkout`) : OK, sans erreur ni avertissement sur les
  fichiers de la mission.

## Crash P0 du détail — reproduction et correction

Premier passage réel de la suite UI (p3) : **tous** les tests ouvrant un détail
de séance échouaient par crash de l'application (fin brutale du processus
signalée par le runner de tests), message console :
`Charts/ConcreteScale+Continuous.swift:182: Precondition failed: Linear scale
domain must contain two values`.

Méthode d'identification (instrumentation temporaire, retirée après
diagnostic) :

1. Journal en fichier des constructions de cartes + domaines effectifs de
   chaque graphique : le crash survient après le premier graphique rendu,
   domaines Y/X apparemment valides.
2. Bissection par filtre initial (argument de lancement temporaire) : tous les
   filtres contenant au moins un `IWMetricChart` crashent ; les graphiques
   bruts (profil altimétrique, hypnogramme, mesures nocturnes) passent.
3. Bissection des modificateurs du composant : retirer la catégorisation
   `foregroundStyle(by:)` ET l'échelle explicite fait passer ; conserver la
   catégorisation avec `chartForegroundStyleScale(range: [tint])` (sans domaine
   explicite) fait aussi passer.

Cause exacte : `chartForegroundStyleScale(domain: [Int], range:)` avec un
domaine de catégories à une seule valeur déclenche une assertion interne de
Charts sur iOS 27.3 (échelle linéaire dégénérée). Correction définitive dans
`iOS/IWMetricChart.swift` : plage imposée uniquement
(`.chartForegroundStyleScale(range: [tint])`), domaine déduit des données ; la
catégorisation par segment est conservée (indispensable à l'interruption de la
courbe aux trous de mesure). Garde-fous complémentaires : domaine Y explicite
élargi si série parfaitement constante (IWMetricChart, profil altimétrique,
mesures nocturnes).

Vérification post-correction : smoke test du détail complet (toutes les cartes,
tous les graphiques) sans crash sur simulateur iPhone 17 ; puis suite UI
complète (voir ci-dessous).

## Suite UI simulateur (iPhone 17)

Lancée via xcodebuild (scheme `iWorkout`, `-only-testing:iWorkoutUITests`),
deux passages : apparence forcée **clair** puis **sombre**
(`/tmp/iw-ui01-appearance`), captures dans `$TMPDIR/iw-ui01-shots/`.

Adaptations et ajouts (`Tests/iWorkoutUITests/ScreensUITests.swift`) :

- `test_08_detail_sections` : navigation par les NOUVEAUX filtres horizontaux
  (Performance, Cardio, Parcours, Météo, Sommeil) — remplace les puces
  ancres supprimées.
- `test_17_filters_c04` (§13) : filtre Cardio masque la carte parcours et
  conserve la carte FC ; second appui sur le filtre actif → retour « Tous »
  (le parcours réapparaît).
- `test_18_axis_c04` (§3/§4) : bascule [Distance | Temps] posée sur la carte
  allure/vitesse change l'abscisse de tous les graphiques.
- `test_19_fullscreen_map_c04` (§2) : appui sur la miniature STATIQUE ouvre
  la carte interactive plein écran (fullScreenCover) ; recentrage sur le
  parcours ; fermeture ; le mode de coloration est conservé.
- `test_14` (captures cartes) et `test_16` (ouverture de 20 séances réelles
  sans crash) conservés.

Résultats : voir VALIDATION.md.

## Validation physique (iPhone, course 13 km réelle)

À consigner dans VALIDATION.md : splits et tableau compact, D+/D− vs Santé,
humidité complétée, cadence vs Exercice d'Apple, puissance absente
explicitement, 3 modes parcours + plein écran (10 cycles Uni→Allure→FC→Uni),
tous les filtres, tous les curseurs, hypnogramme sur nuits renseignées,
anciennes séances pré-C02, absence de crash (ouverture ×N, redémarrage).
