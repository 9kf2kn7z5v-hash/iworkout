# Checklist IW-UI-01-C01

Légende : [ ] à faire · [x] fait et vérifié · [~] en cours

## 1. Corrections P0

- [x] P0-A1 Diagnostic allure : cause = fixtures (`DemoSessionSeeding` génère les
      `paceSamples` avec `3600 / v_mps` au lieu de `1000 / v_mps`, confusion m/s ↔ km/h,
      facteur 3,6 → ~1161 s/km au lieu de ~322 s/km) + affichage du graphique en secondes
      brutes (axes et chips min/moy/max sans format min:s). Le calcul du résumé
      (`FleetStatsCalculator`, distance/durée) est correct. Preuve : captures IW-UI-01
      (stats + détail) et lecture directe du code.
- [x] P0-A2 Corriger les formules d'allure des fixtures (1000 / v_mps, 2 séances).
      Vérifié : test hôte `fixture_pace_consistency` (plage 4'00"–7'30"/km, cohérence
      globale/instantanée ±10 %) + captures (chips 4'50"–6'04"/km).
- [x] P0-A3 Graphique d'allure (détail) : axe Y en min:s/km (ou min:s/mi), chips
      min/moy/max en min:s, curseur en min:s — métrique ET impérial.
      Vérifié : captures `detail_bottom` (clair + sombre), `activities_imperial`.
- [x] P0-A4 Graphique d'évolution d'allure (statistiques) : axe Y en min:s/km (ou /mi),
      conversion impériale de la valeur tracée. Vérifié : code + capture `stats`.
- [x] P0-B « Aucune séance sur cette période » : conditionner l'affichage à
      `period_sessions.isEmpty` (cohérent avec la synthèse), plus jamais à une liste
      de buckets toujours remplie. Vérifié : capture `stats` (3 séances, pas de message).
- [x] P0-C Tests hôte des incohérences corrigées (fixtures + formats d'axe).
      Vérifié : 12 nouveaux tests verts (suites dédiées + FormattersTests).

## 2. Accueil — carte Dernière course

- [x] Grille 2 × 2 : distance | durée / allure | FC moyenne.
- [x] Supprimer les cartes imbriquées superflues (cellules plates, pas de fond
      arrondi par cellule).
- [x] Espacements/alignements harmonisés (tokens IWTheme).
      Vérifié : captures `home` clair + sombre.

## 3. Activités — composition des cartes

- [x] Miniature du parcours à gauche (conservée, 64 pt).
- [x] Distance en 22 pt semibold.
- [x] Date et nom de séance en texte secondaire.
- [x] Durée, allure moyenne et FC moyenne lisibles (FC ajoutée à la carte).
- [x] Source de l'activité discrète.
- [x] Aucun texte tronqué (pas de lineLimit/minimumScaleFactor qui coupe).
      Vérifié : captures `history` clair + sombre (+ `activities_largetext`).

## 4. Détail de séance

- [x] Résumé principal regroupant distance, durée, allure, FC moyenne visible dès
      l'ouverture (avant tout le reste).
- [x] Carte du parcours immédiatement après ce résumé.
- [x] Tab bar masquée sur le détail (`.toolbar(.hidden, for: .tabBar)`), idem détail
      Santé importé et comparaison.
- [x] Navigation retour native conservée (push dans la NavigationStack existante).
- [x] Navigation rapide : puces Performance / Cardio / Parcours / Météo / Récupération
      (scrollTo ancres).
- [x] Aucune métrique existante supprimée (grille détaillée conservée, titre ajusté).
      Vérifié : captures `detail_top`, `detail_section_*`, `health_detail_top`,
      `comparison` (clair + sombre).

## 5. Graphiques

- [x] Axes et unités adaptés par métrique (km, h, bpm, spm, W, min:s/km|mi).
- [x] Variations lisibles sans déformation (domaine auto sans zéro forcé pour
      FC/cadence/puissance/allure).
- [x] Statistiques min/moy/max harmonisées et formatées selon l'unité de chaque
      métrique.
- [x] Curseur synchronisé vérifié (point le plus proche, tolérance adaptée à la
      décimation ; correction de la double conversion impériale au curseur).
- [x] Statistiques calculées sur les données sources avant décimation (logique
      déplacée dans iWorkoutShared, testée sur hôte).
      Vérifié : captures `detail_mid`/`detail_bottom` + test hôte dédié.

## 6. Statistiques — ordre imposé

- [x] 1 sélecteur de période · 2 synthèse · 3 graphiques de progression ·
      4 records · 5 charge · 6 indicateurs physiologiques (VO2max en dernier,
      jamais une grande carte indisponible en tête).
      Vérifié : captures `stats` + `stats_bottom` (clair + sombre).

## 7. Sécurisation du mode démonstration

- [x] Fixtures (`DemoSessionSeeding`) sous `#if DEBUG` + argument de lancement
      requis ; aucun effet sans les deux.
- [x] Live synthétique (`seed_demo_live_snapshot`) et apparence forcée sous
      `#if DEBUG`.
- [x] Fixture activité Santé de vérification injectée uniquement en mode
      démonstration + Debug.
- [x] Le script de tests hôte compile avec `-DDEBUG` (fixtures testables sur hôte).
      Vérifié : build iOS + build watchOS (module partagé) + tests hôte.

## 8. Validation

- [x] Build simulateur iPhone 17 BUILD SUCCEEDED (Swift 6 strict).
- [x] 259 tests hôte existants conservés + nouveaux tests verts (271 au total).
- [x] Suite UI étendue : sections météo + récupération du détail, comparaison,
      détail Santé importé, bas des statistiques, textes agrandis (13 tests).
- [x] Captures complètes clair + sombre (50 captures inspectées).
- [x] Livrables project-management/ui/IW-UI-01-C01/ + archive zip (liste blanche).
- [x] TASK_STATE.md + checkpoint.json mis à jour.

## Gelés (hors périmètre)

- Configuration de signature (project.yml, team, profils) : non modifiée.
- Refonte Apple Watch : non commencée.
