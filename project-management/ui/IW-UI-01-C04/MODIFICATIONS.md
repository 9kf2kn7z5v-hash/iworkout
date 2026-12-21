# Modifications (IW-UI-01-C04)

Référentiel : HEAD `d277d00` + diff non commité IW-STABILITY-01 (conservé,
non écrasé), branche `fix/iw-01-deploy-fix`. Provisioning inchangé
(project.yml : seule la régénération XcodeGen des références de fichiers et
des schemes ; team et profils intacts).

## Fichiers nouveaux

- `Shared/Metrics/MetricChartSeries.swift` — axe commun [Distance | Temps],
  points préparés (temps écoulé + km cumulés réels), découpage en segments
  continus (seuils 90 s / 0,2 km).
- `Shared/Metrics/PaceSpeedSeries.swift` — métrique allure/vitesse :
  résolution sur les données réellement enregistrées ou conversion exacte
  (v = 3600/a ; a = 1000/v), provenance retournée explicitement.
- `iOS/IWMetricChart.swift` — composant commun des graphiques de course :
  LineMark interrompue entre segments, RuleMark curseur, PointMark valeur,
  chartXSelection, min/moyenne/max au-dessus, domaine d'abscisse réel.
- `iOS/RouteMapViews.swift` — parcours : miniature STATIQUE (fond
  MKMapSnapshotter mis en cache + tracé dessiné, repli hors connexion),
  coloration Uni/Allure/FC par splits avec bornes réelles, carte interactive
  plein écran (fullScreenCover : zoom, déplacement, recentrage, fermeture,
  mode conservé).
- `Tests/iWorkoutSharedTests/MetricChartSeriesTests.swift` — tests du
  découpage en segments et de la préparation des points.

## §1 Carte Résumé

`iOS/SessionDetailCards.swift` : grille compacte deux colonnes alignées —
FC moyenne/max côte à côte, puissance moyenne/max côte à côte ; durée, temps
total, allure, vitesse, calories, pas conservés ; couleurs par famille de
données. Statistiques de puissance des séances importées calculées depuis la
série réelle (importateur + backfill).

## §2 Parcours (miniature statique + plein écran)

`iOS/RouteMapViews.swift` (nouveau) : miniature 210 pt pleine largeur, coins
12 pt, cadrage automatique du parcours complet (région englobante) ; aucun
geste intercepté (image simple, appui → plein écran) ; picker [Uni | Allure |
FC] ; tracé de base toujours visible, segments colorés par splits avec
légende aux bornes réelles ; départ/arrivée marqués ; cache du fond
cartographique (pas de re-rendu au changement de mode) ; repli sans fond
hors connexion. Supprimés de `iOS/SessionDetailIOSView.swift` : l'ancienne
miniature interactive (Map dans la carte) et l'ancien `TrackColorMode`
local.

## §3 Système de graphiques commun

`iOS/IWMetricChart.swift` + `Shared/Metrics/MetricChartSeries.swift` (neufs) :
axe global [Distance | Temps] (Distance par défaut) porté par le détail et
partagé par toutes les cartes de course ; axe distance = km cumulés réels
0 → total (points sans km écartés, jamais d'abscisse inventée) ; axe temps =
temps écoulé mm:ss / hh:mm:ss ; curseur vertical synchronisé entre tous les
graphiques (binding unique, réinitialisé au changement d'axe) ; interruption
de courbe au-delà des seuils 90 s / 0,2 km ; hauteur 160 pt ; min/moyenne/max
au-dessus ; unités explicites.

Fiabilité (corrections trouvées pendant la validation des captures) :

1. **Crash P0** : sur iOS 27.3, imposer un domaine de catégorie explicite à
   une valeur (`chartForegroundStyleScale(domain: [Int], range:)`) déclenchait
   l'assertion interne de Charts « Linear scale domain must contain two values »
   dès le premier rendu du détail. Correction : seule la PLAGE de teintes est
   imposée (`chartForegroundStyleScale(range: [tint])`), le domaine de
   catégories étant déduit des données ; la catégorisation
   `foregroundStyle(by: segment)` est conservée car elle assure l'interruption
   de la courbe entre segments.
2. **Ruptures de courbe fausses** : le seuil de rupture fixe de 0,2 km
   (axe distance) était en dessous du pas d'échantillonnage normal des séries
   fenêtrées (cadence 60 s : ~180 m entre deux points à allure de course) —
   la courbe était morcelée en dizaines de micro-segments dont des points
   isolés invisibles. Le seuil est maintenant adaptatif : max(seuil absolu,
   2,5 × percentile 25 des écarts successifs de la série) ; un trou réel
   (pause, coupure GPS) reste bien plus grand et rompt toujours la courbe.
3. **Domaine Y dégénéré** : garde-fou de domaine Y explicite élargi quand
   toutes les valeurs tracées sont identiques (série constante) dans
   IWMetricChart, le profil altimétrique et les mesures nocturnes.
4. **Sidecar d'analyse obsolète (courbes effondrées sur la dernière abscisse)** :
   le sidecar `<id>.analysis.json` n'était invalidé que par sa version de
   formule. Quand la séance source changeait ensuite (le seed démo réécrit les
   séances avec l'heure courante à chaque lancement ; un enrichissement
   réécrit aussi une séance importée), la série de distance du sidecar restait
   décalée dans le temps : tous les horodatages des autres séries tombaient
   après la fin de la série du sidecar et l'interpolation de km renvoyait la
   valeur finale pour chaque point — toutes les courbes en mode Distance
   s'effondraient sur la dernière abscisse. Correction : le sidecar porte
   désormais une empreinte SHA-256 de la séance source ; au chargement, un
   sidecar sans empreinte (version antérieure) ou dont l'empreinte ne
   correspond plus est recalculé (la récupération déjà calculée est conservée
   au recalcul). Tests hôte dédiés + vérification sur deux lancements
   consécutifs (re-seed → recalcul → séries réalignées).
5. **Origine d'axe « 0 m » sur un axe en km** : la graduation zéro des
   graphiques en mode Distance affichait « 0 m » (formatage mètres pour toute
   valeur < 1 km) alors que l'axe est en km cumulés. L'origine est maintenant
   toujours affichée « 0 km » ; les autres graduations conservent le formatage
   commun (unités explicites exigées par §3).
6. **Plein écran parcours jamais vérifié (test_19 et test_20 vides)** : les
   tests passaient sans exécuter le flux plein écran. Cause (vérifiée par
   sondes UI successives) : en SwiftUI, un identifiant d'accessibilité posé
   sur un conteneur se PROPAGE à tous les éléments enfants et masque leurs
   propres identifiants. Trois corrections :
   - `card-parcours` porté par l'EN-TÊTE seul de la carte (`SectionCard`
     accepte `headerAccessibilityID`) : posé sur toute la carte, il masquait
     `route-mini` (la zone de tracé 350×210 pt portait « card-parcours ») ;
   - `route-fullscreen` posé sur la carte AVANT le `safeAreaInset` : posé
     après, il se propageait au sélecteur et aux boutons du bandeau et
     masquait `route-recenter` / `route-close` (le recentrage était ignoré
     silencieusement sur l'appareil) ;
   - identifiants dédiés aux deux sélecteurs Uni/Allure/FC
     (`route-mini-picker`, `route-mode-picker`) : une requête globale
     `buttons["Allure"]` atteignait le « Allure » de la carte allure/vitesse,
     et le sélecteur de la miniature pouvait rester hors écran au moment du
     tap (mode non changé, assertion de conservation faussement possible).
   La zone de tracé est regroupée en élément d'accessibilité unique
   (`.accessibilityElement(children: .ignore)`) portant `route-mini` + trait
   bouton. `test_19` exécute alors réellement : appui → plein écran, mode
   conservé (segment Allure sélectionné, vérifié sur le sélecteur plein
   écran), recentrage, fermeture, captures dédiées ; `test_20` (appareil)
   retrouve aussi recentrage/fermeture et ses 10 cycles de modes.
7. **Curseur effacé au relâchement du geste (non capturable, non lisible)** :
   la sélection `chartXSelection` est éphémère — remise à nil dès la fin du
   geste, donc la règle/le point/la lecture disparaissaient immédiatement
   (et un simple appui sans déplacement ne génère aucun événement).
   Correction dans `IWMetricChart` : la dernière abscisse sélectionnée
   non nulle est conservée (`lastSelectionX`, mis à jour via `onChange`) et
   affichée tant qu'un nouveau geste ne la remplace pas ; elle est remise à
   nil au changement d'axe Distance ↔ Temps (l'abscisse serait dans l'unité
   de l'ancien axe). Le curseur reste synchronisé entre tous les graphiques
   (binding partagé inchangé). Vérifié par journal temporaire des événements
   de sélection (simulateur) : drag → valeurs successives → nil au
   relâchement, curseur visible ensuite sur toutes les cartes ; captures
   `c04_cursor_fc` (clair + sombre) et `real_run_cursor_fc` (appareil).

## Refonte du plein écran parcours (directive utilisateur, 21/12 ~13:00)

La refonte a été réalisée en cours de mission sur instruction de
l'utilisateur, dans `iOS/RouteMapViews.swift` et
`Tests/iWorkoutUITests/ScreensUITests.swift`, puis affinée par l'utilisateur
lui-même dans Xcode (effet Liquid Glass, identifiants par bouton, test_19
adapté). L'état final de ces fichiers est la version de l'utilisateur,
préservée telle quelle par OpenCode (aucun écrasement) et intégrée au
binaire des passes finales p15bis/p16 et device :

- Plein écran refondu dans l'esprit de la barre Photos iOS 26 : le sélecteur
  de modes est une **pilule flottante BAS** (capsule translucide centrée,
  largeur ajustée au contenu, icône + libellé 11 pt par mode, halo animé sur
  le mode actif) au lieu du bandeau supérieur ; les actions recentrage /
  fermeture sont **deux boutons icônes en haut à droite**.
- Effet **Liquid Glass natif** (`glassEffect(.regular, in: Capsule()/Circle())`,
  SwiftUICore, `#available(iOS 26.0, *)`) avec repli `.ultraThinMaterial` sur
  iOS 17, dans les deux modes clair et sombre.
- Identifiants d'accessibilité **par bouton** de la pilule
  (`route-mode-none` / `route-mode-pace` / `route-mode-heartRate`, suffixe =
  raw value de `TrackColorMode`) + trait `isSelected` sur le mode actif ;
  `test_19` adapté par l'utilisateur :
  assertion `isSelected` sur `route-mode-pace` (mode Allure conservé) +
  3 nouvelles captures des trois modes (`c04_map_mode_parcours`,
  `c04_map_mode_allure`, `c04_map_mode_fc`).

## §4 Allure / Vitesse

`iOS/SessionDetailCards.swift` : une carte, deux sélecteurs [Allure |
Vitesse] × [Distance | Temps] ; allure par défaut min/km (axe Y inversé),
vitesse km/h (mph en impérial) ; `PaceSpeedSeries` (nouveau) : mêmes données
valides, conversion mathématique correcte quand une seule série est
enregistrée, provenance affichée en pied de carte.

## §5 Fréquence cardiaque

Carte FC indépendante : min/moyenne/max, courbe rouge, axe partagé, valeur
bpm au point sélectionné, curseur synchronisé ; dérive de FC et découplage
aérobie conservés en complément.

## §6 Zones cardiaques

Réorganisation : quatre lignes par zone (numéro + signification / bornes
min–max configurées / barre colorée + pourcentage / durée exacte alignée à
droite) ; couleurs Z1 gris, Z2 bleu, Z3 vert, Z4 orange, Z5 rouge (nouveau
token `IWTheme.zoneCardColors`) ; les cinq zones affichées y compris à 0 % ;
pourcentages sur le temps classifiable ; temps sans mesure affiché séparément
; TRIMP conservé en pied de carte.

## §7 Puissance

Importateur : statistiques moyenne/max calculées depuis la série réelle
(jamais inventées) ; backfill des séances importées v1 (voir §10). Carte
violette sur le système commun : min/moyenne/max W, axe partagé, valeur au
curseur ; indisponibilité explicite quand HealthKit ne fournit rien.
Détail : `project-management/ui/IW-UI-01-C04/AUDIT-PUISANCE.md`.

## §8 Cadence

`Shared/Metrics/SampleSeriesMath.swift` : nouvelle dérivation par fenêtres
temporelles fixes de 60 s sur les pas cumulés — interpolation linéaire entre
valeurs cumulées consécutives (aucun pic sur série condensée), fenêtre sans
pas → interruption de courbe, normalisation (doublons, recules du compteur),
fenêtre finale incomplète sans échantillon. Appelants mis à jour
(importateur, enrichissement, séries de graphique). Provenance affichée mise
à jour ; repli sur les échantillons bruts du moteur sans série de pas.
Détail : `project-management/ui/IW-UI-01-C04/AUDIT-CADENCE.md`.

Correction trouvée pendant la validation des captures : un compteur de pas
déjà non nul à l'instant T0 (compteur absolu hérité — c'était le cas du
fixture démo, dont le compteur démarrait à ~176 pas) produisait un pic
artificiel dans la première fenêtre (~351 spm au lieu de ~176). Le compteur
est maintenant rebasé sur sa première valeur quand celle-ci est non nulle à
T0 ; seul le débit de la séance est compté (test hôte dédié).

## §9 Biomécanique

Carte biomécanique : longueur de pas affichée avec DEUX courbes alignées
(longueur m + allure min/km) — deux graphiques superposés, même axe X, même
domaine, même curseur partagé, deux valeurs lues au point sélectionné ;
oscillation verticale, contact au sol et pas cumulés conservés sur le
système commun.

## §10 Altimétrie + backfill historique

- `iOS/HealthKitActivityReader.swift` : relise d'une activité précise par
  identifiant HealthKit (fenêtre ±1 j autour de la date de la séance).
- `Shared/Models/HealthWorkoutImporter.swift` : `importerVersion` 2 ;
  fonction d'enrichissement (champs vides seulement : dénivelé déclaré,
  puissance, cadence fenêtrée, humidité ; bump de version).
- `iOS/PhoneAppModel.swift` : backfill au démarrage des séances importées
  antérieures à la v2 (aucune requête si tout est à jour).
- Invalidation de l'analyse par passage du schéma en version 4
  (`SessionAnalysis.currentVersion`) : recalcul au premier accès, rapport de
  récupération conservé.
- Carte altimétrie : D+/D− avec provenance (métadonnées HealthKit en priorité
  absolue, calcul GPS documenté en repli), altitudes min/max, départ/arrivée,
  profil, pentes.

## §11 Performance

`iOS/SessionAnalysisSections.swift` : tableau compact des splits
(Km | Allure | FC | D+ | D− | Cad | Pui) avec dernier km partiel, meilleur km
surligné ; meilleur kilomètre, km le plus lent, dernier km partiel, écart,
régularité ; temps standards 400 m, 800 m, 1 km, 1 mile, 3 km, 5 km, 10 km
(+ demi-marathon si couvert) — plafonnés à la distance totale réelle, aucune
extrapolation ; diagnostic « carte vide » explicite (séances sans série de
distance). `Shared/Metrics/SessionRecords.swift` : ajout du mile (1609,344 m)
et du 3 km aux distances standards. `SplitRow` (brique obsolète) supprimé de
`iOS/DesignComponents.swift`.

## §12 Météo

- `iOS/HealthKitActivityReader.swift` : clés officielles HealthKit
  (HKMetadataKeyWeatherTemperature / HKMetadataKeyWeatherHumidity) en
  priorité, clés tierces en repli.
- `Shared/Weather/ArchiveWeatherService.swift` : observation horaire complète
  (tous les champs, indice UV inclus) ; complétion CHAMP PAR CHAMP d'une
  observation existante partielle (jamais d'écrasement, provenance d'origine
  conservée, complétion datée) ; détection des champs manquants.
- `iOS/PhoneAppModel.swift` : ouverture du détail — séance sans observation
  → requête complète ; observation partielle jamais complétée → complétion
  champ par champ ; persistance datée (aucune re-requête à chaque ouverture).
- `iOS/SessionDetailCards.swift` : carte météo avec T°, ressenti, humidité,
  vent, rafales, direction, pression, précipitations, indice UV, sources et
  dates ; mention de la complétion archivée quand elle a eu lieu.

## §13 Filtres

`iOS/SessionDetailIOSView.swift` : suppression des ancres de navigation
rapide ; nouveau sélecteur horizontal de filtres (Tous | Performance |
Cardio | Parcours | Biomécanique | Altimétrie | Météo | Sommeil | Qualité)
fixé en haut de l'écran (safeAreaInset) ; Tous par défaut ; un seul filtre
actif ; re-appui sur le filtre actif → Tous ; repositionnement du défilement
au début du contenu ; capsules 12–13 pt Dynamic Type, actif fond bleu texte
blanc, inactif fond secondaire texte principal ; résumé permanent quel que
soit le filtre ; contenu et ordre internes des cartes inchangés.

## Projet / tests

- `iWorkout.xcodeproj` régénéré (XcodeGen) : ajout des quatre nouveaux
  fichiers source ; diffs IW-STABILITY-01 préservés (team, test files).
- `Shared/Demo/DemoSessionSeeding.swift` : correction du fixture de
  vérification — la série de pas des séances complètes était non cumulée
  (copie de la cadence) ; remplacée par un vrai compteur cumulé cohérent
  avec le tracé.
- Tests hôte : `SampleSeriesMathTests` (+4 : cadence fenêtrée),
  `ArchiveWeatherServiceTests` (+3 : complétion champ par champ),
  `MetricChartSeriesTests` (nouveau, +5 : segments/préparation).
- Suite UI : `test_08` adapté aux filtres ; nouveaux `test_17`
  (comportement des filtres), `test_18` (bascule d'axe globale + curseur :
  drag sur le tracé FC, capture `c04_cursor_fc`), `test_19`
  (miniature statique → plein écran, recentrage, fermeture, 3 captures des
  modes de la pilule flottante). `test_20` (appareil) étendu : bascule d'axe
  Temps/Distance sur la vraie course (`real_run_axis_temps`) + drag curseur
  FC (`real_run_cursor_fc`).
- `test_17` étendu aux capsules HORS ÉCRAN de la barre de filtres (Météo à
  droite, retour « Tous » depuis la gauche) : un balayage posé sur le
  ScrollView de la barre est capté par la page verticale et ne défile pas la
  barre (vérifié par sonde UI, simulateur et appareil) ; le helper de test
  effectue désormais le balayage sur une capsule visible, dans le sens de la
  capsule cible. Aucun code applicatif modifié : la barre se défille
  normalement au doigt.
