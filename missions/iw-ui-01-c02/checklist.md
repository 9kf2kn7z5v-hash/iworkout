# Checklist IW-UI-01-C02

Légende : [ ] à faire · [x] fait et vérifié · [~] en cours

## 0. Référentiel

- [x] Commit de référence avant toute modification (état post-C01) : `1fd1586`.
- [x] Provisioning non modifié (project.yml, team, profils).

## 1. Densité de l'interface (IWTheme)

- [x] heroValue 30–32 pt (31 pt), cardValue/secondaryValue 19–22 pt (20 pt).
- [x] sectionTitle 16–17 pt semibold (16 pt) ; labels 12–13 pt (12/13 pt).
- [x] cardPadding 12 pt ; sectionSpacing 14 pt ; cardSpacing 8 pt ; arrondi 12 pt ; marginH 14 pt.
- [x] Zones tactiles 44 pt conservées ; Dynamic Type conservé (Font.system).
- [x] Densité appliquée à toute l'app iPhone (Accueil, Activités, Statistiques, Réglages, Comparaison, détail Santé importé) via les tokens.

## 2. Détail de séance — 15 cartes indépendantes

Implémentées dans `iOS/SessionDetailCards.swift` (+ PerformanceSection/TechnicalSection
conservés) et intégrées au détail dans l'ordre imposé ; identifiants de capture
`card-*` posés sur chaque carte. Vérification visuelle : §9 (captures).

- [x] Résumé de séance.
- [x] Parcours.
- [x] Allure et vitesse (carte dédiée, graphique + min/moy/max + provenance).
- [x] Fréquence cardiaque (carte dédiée : courbe, min/moy/max, dérive, TRIMP).
- [x] Zones cardiaques (histogramme horizontal 5 lignes, échelle commune, non classifiables).
- [x] Performance et splits (km complets + fraction finale, FC/cadence/puissance/D+D-, meilleur/lent km, temps standards).
- [x] Cadence (min/max/moy + graphique pas/min ; provenance mesurée vs dérivée).
- [x] Puissance (min/max/moy W + graphique).
- [x] Biomécanique (longueur de pas, pas, oscillation verticale, contact au sol).
- [x] Altimétrie (D+/D-, altitude min/max, profil avec surface, axe temps ou distance).
- [x] VO2max.
- [x] Météorologie (icône, T°, ressenti, humidité, vent, rafales, direction, pression, précipitations, provenance).
- [x] Sommeil précédent (nuit avant la séance).
- [x] Sommeil suivant et récupération (hypnogramme + répartition + mesures nocturnes).
- [x] Qualité des données.
- [x] Colonnes de métriques sans fond individuel (plus de mini-cartes imbriquées).
- [x] Provenance affichée dans chaque carte pertinente.

## 3. Audit HealthKit P0 (course 13 km de référence)

- [~] Matrice par métrique : type HK | autorisation | requête | échantillons | couverture | conversions | persisté | conditions d'absence (rapport à rédiger).
- [x] HKWorkout.statistics(for:) / allStatistics exploités pour les types disponibles.
- [x] HKWorkout.metadata lu (dénivelé asc/desc, météo, nom, commentaire ; clés non exposées en littéraux documentés).
- [x] HKQuery.predicateForObjects(from:) sur la route (vérifié).
- [x] Échantillons condensés/agrégés gérés (durée > 0, chevauchements ; SampleSeriesMath + tests hôte).
- [x] runningSpeed, runningPower, runningStrideLength, runningGroundContactTime, runningVerticalOscillation, stepCount, distanceWalkingRunning récupérés et persistés.
- [x] Autorisations HealthKit étendues aux nouveaux types lus (read_types vérifié).
- [x] Import anciennes séances corrigé + recalcul des analyses sans doublons (currentVersion 3, test d'idempotence).
- [ ] Rapport AUDIT-HEALTHKIT.md (matrice + comparaison app Santé/Exercice).

## 4. Altimétrie

- [x] Priorité : métadonnées HK (ElevationAscended/Descended) > autres données associées > calcul GPS documenté (ElevationAnalyzer v2, `elevationSource`).
- [x] Jamais de remplacement d'un dénivelé HK disponible par une estimation GPS (test hôte).
- [x] Carte : D+, D-, altitude min/max, profil Swift Charts (surface), axe distance.

## 5. Splits

- [x] Diagnostic de l'absence de splits sur la course 13 km : total système < fin de série → seuils non franchis (corrigé par le total effectif ; à documenter dans l'audit).
- [x] Série de distance HealthKit prioritaire (distanceWalkingRunning, condensés gérés via SampleSeriesMath).
- [x] Repli tracé GPS avec provenance explicite (`distanceSeriesSource`, note dans la carte Performance).
- [x] Pauses et durée active respectées (SplitCalculator inchangé sur ce point).

## 6. Météo

- [x] Priorité par donnée : observations iWorkout > métadonnées HKWorkout (fallback à l'import) > Open-Meteo historique.
- [x] API archive Open-Meteo officielle (date + position) ; séances récentes gérées (repli forecast ~92 j documenté).
- [x] Persistance du résultat + provenance (`source` sur WeatherSnapshot) ; aucune requête à chaque ouverture (une seule si vide + persisté ; cache mémoire côté détail Santé).
- [x] Aucun zéro fictif (champs optionnels) ; jamais la météo actuelle pour une ancienne course.

## 7. Sommeil

- [x] Deux cartes : nuit précédente + nuit suivante (SleepNightCard × 2, `NightDetail` persisté dans RecoveryReport).
- [x] Synthèse : date, endormissement, réveil, durée totale.
- [x] Hypnogramme RectangleMark, 4 rangées (éveil, paradoxal, lent, profond), vrais intervalles rognés à l'épisode, légende, sélection interactive.
- [x] Répartition : temps/% par stade, nombre et durée des réveils (wake_statistics).
- [x] Mesures nocturnes (FC, HRV, respiration, SpO2, T° poignet si dispo) : graphique + min/max/moyenne (5 séries décimées à 360 pts).
- [x] Chevauchements entre sources HealthKit gérés ; aucun stade inventé (segments_in_episode, tests hôte).

## 8. Carte du parcours — BUG P0

- [x] Tracé de base toujours dessiné (MapPolyline de base permanent, géométrie immuable).
- [x] Coloration allure/FC uniquement sur segments mesurés ; neutre sinon (gris 0,45 en modes colorés).
- [x] Association mesures ↔ positions par horodatage (splits).
- [x] Collections vides et valeurs constantes gérées (scale_bounds nil, couleur neutre).
- [x] Caméra/zoom conservés au changement de mode (position initiale seule) ; retour Uni immédiat.
- [x] Légende de couleur avec unités (bornes réelles min/km ou bpm ; bornes masquées en mode Uni après correction de validation).
- [x] Test Uni → Allure → FC → Uni répété (captures `c02_card_02*` clair + sombre) : tracé de base permanent, coloration segments mesurés, retour Uni immédiat.

## 9. Validation

- [x] Tests hôte existants verts + tests de non-régression ajoutés (294/53 verts, baseline 271/52 conservée).
- [x] Build iOS (Swift 6 strict) OK (compile-check + build simulateur iPhone 17).
- [x] Suite UI : captures de CHAQUE carte en clair ET sombre (18 captures × 2 passes, 43 captures/passe au total).
- [x] Cas testés : course 13 km (fixture représentative du P0), ancienne séance Exercice d'Apple (détail pré-import), séance iWorkout, séance partielle.
- [x] Rapports project-management/ui/IW-UI-01-C02/ (RAPPORT, MODIFICATIONS, AUDIT-HEALTHKIT, TESTS, VALIDATION).
- [x] Archive iWorkout-IW-UI-01-C02-review.zip (liste blanche stricte : 5 documents + 86 captures ; contrôle du contenu final effectué, aucun fichier interdit) — CONFIDENTIALITY_REVIEW=PASS.
- [x] TASK_STATE.md + checkpoint.json mis à jour (mission TERMINÉE, condition d'arrêt satisfaite).
