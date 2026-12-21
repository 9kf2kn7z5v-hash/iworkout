# Corrections P0 (IW-UI-01-C01)

## P0-A — Allure incohérente entre résumé et graphique

### Symptôme observé (captures IW-UI-01, avant correction)

- Résumé de séance et synthèse : allure moyenne **5'32"/km** (calcul correct :
  distance / durée active).
- Graphique d'allure du détail : courbe et graduations autour de **~19'20"/km**
  (valeurs en secondes brutes ~1160 s/km), chips min/moyenne/max illisibles.

### Causes racines (diagnostic confirmé par lecture du code + captures)

1. **Fixtures de vérification erronées** : `DemoSessionSeeding` générait les
   séries d'allure instantanée avec la formule `3600 / vitesse` alors que la
   vitesse des points GPS est en m/s ; l'allure en s/km vaut `1000 / vitesse`.
   Confusion m/s ↔ km/h, facteur 3,6 → ~1161 s/km au lieu de ~322 s/km sur les
   deux séances concernées. Le calcul de synthèse (distance/durée) n'était pas
   touché : d'où l'écart résumé/graphique.
2. **Affichage en secondes brutes** : le graphique d'allure (détail), ses axes,
   ses chips min/moyenne/max et le curseur affichaient la valeur stockée (s/km)
   sans format min:s ; aucune conversion pour le système impérial sur l'axe.

### Corrections

- `Shared/Demo/DemoSessionSeeding.swift` : formules d'allure corrigées
  (`1000 / vitesse m/s`) sur les deux séances qui en portent ; commentaire
  explicite de l'unité.
- `Shared/Formats/Formatters.swift` : nouvelle fonction `pace_tick_string`
  (graduation d'axe en `M'SS"/km` ou `M'SS"/mi` selon le système d'unités, la
  valeur transmise étant déjà dans l'unité affichée).
- `iOS/SynchronizedChartsView.swift` :
  - axe Y du graphique allure/vitesse gradué en min:s par unité affichée
    (métrique ET impérial) ;
  - chips min/moyenne/max formatées dans l'unité de la métrique (min:s/km ou
    min:s/mi pour l'allure, km/h ou mph pour la vitesse) ;
  - curseur : la valeur lue est l'allure brute s/km, convertie une seule fois à
    l'affichage — correction de la **double conversion impériale** (l'ancienne
    chaîne convertissait s/km → s/mi puis reconvertissait s/mi → s/mi).
- `iOS/StatsDashboardView.swift` : graphique d'évolution des allures tracé dans
  l'unité du système (s/km métrique, s/mi impérial) avec graduations min:s.

### Preuve après correction (captures de cette mission)

- Chips allure du détail : Min 4'50"/km · Moyenne 5'23"/km · Max 6'04"/km ;
  graduations d'axe 4'10"/km → 6'40"/km ; résumé 5'32"/km — cohérent.
- Impérial (capture `activities_imperial`) : 3'26"/mi, 3'41"/mi, 3'14"/mi.
- Tests hôte : plage réaliste imposée sur les fixtures (4'00" à 7'30"/km) et
  cohérence allure globale vs moyenne instantanée (±10 %).

## P0-B — « Aucune séance sur cette période » incohérent avec la synthèse

### Symptôme

Le message vide s'affichait alors que la synthèse de la même période affichait
des séances : la condition testait la liste des **buckets** (jours/mois),
toujours remplie par construction — condition morte.

### Correction

`iOS/StatsDashboardView.swift` : le message vide est conditionné à
`period_sessions.isEmpty` — la **même source** que la synthèse. L'incohérence
est structurellement impossible ; les graphiques distance/durée partagent la
même condition.

### Preuve

- Capture `stats` (période Semaine, 3 séances) : graphiques présents, aucun
  message vide.
- Capture `stats_bottom` : blocs records/charge/physiologiques intacts.

## Vérifications associées

- Statistiques min/moyenne/max des graphiques recalculées sur les **séries
  sources complètes avant décimation** (logique déplacée dans
  `Shared/Metrics/ChartSeries.swift`, testée sur hôte — un test dédié prouve
  qu'une série dont la décimation ne garde que les pics a bien la moyenne
  source, pas la moyenne du sous-ensemble).
- Curseur synchronisé : point le plus proche de l'axe courant (temps ou
  distance), sans tolérance fixe qui créait des trous quand la décimation
  espace les points.
