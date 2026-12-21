# Checklist IW-UI-01-C04

Case à cocher exhaustive (mise à jour après chaque étape). `[x]` = fait et vérifié.

## Phase 0 — Cadrage
- [x] Lire AGENTS.md, ROADMAP.md, charte graphique (CHARTE-GRAPHIQUE.md), TASK_STATE.md
- [x] Vérifier l'état du dépôt (git status, HEAD) avant toute modification
- [x] Créer `missions/iw-ui-01-c04/` (mandat, checklist, checkpoint)
- [x] Baseline : compile-check + tests hôte verts avant modification (294/294)

## §1 Carte Résumé
- [x] Grille compacte alignée (2 colonnes)
- [x] FC moyenne / FC max côte à côte
- [x] Puissance moy. / Puissance max côte à côte
- [x] Autres métriques conservées (durée, temps total, allure, vitesse, calories, pas)
- [x] Couleurs par famille de données ; valeurs en évidence, libellés discrets
- [x] maxPower/avgPower calculés pour les séances importées (absents aujourd'hui)

## §2 Parcours P0
- [x] Miniature STATIQUE via MKMapSnapshotter (fond cartographique en image)
- [x] Tracé dessiné sur l'image (base toujours visible, segments colorés par-dessus)
- [x] Pleine largeur, hauteur 200–220 pt, coins 12 pt, cadrage auto parcours complet
- [x] Picker segmenté Uni | Allure | FC
- [x] Portions sans mesure : couleur neutre ; bornes réelles en légende
- [x] Départ/arrivée toujours visibles
- [x] Aucun geste intercepté (pas de Map interactive dans la miniature)
- [x] Appui → carte interactive plein écran (fullScreenCover) : zoom, déplacement,
      recentrage, sélecteur Uni/Allure/FC, bouton fermeture, mode conservé
- [x] Repli hors connexion : tracé sans fond cartographique
- [x] Cache du snapshot (pas de re-rendu à chaque changement de mode)
- [x] Test 10 cycles Uni→Allure→FC→Uni (simulateur puis appareil physique)

## §3 Système de graphiques commun
- [x] Composant IWMetricChart (LineMark, RuleMark curseur, PointMark valeur, chartXSelection)
- [x] Sélecteur [ Distance | Temps ] global, Distance par défaut
- [x] Axe distance : km cumulés réels, 0 → distance totale, aucune association fictive
- [x] Axe temps : temps écoulé depuis le début, mm:ss / hh:mm:ss, pas d'heure civile
- [x] Curseur vertical + abscisse + f(x) affichés
- [x] Synchronisation du curseur entre tous les graphiques de course
- [x] Interruption de courbe quand les données sont absentes (segments)
- [x] Hauteur 150–180 pt, typographie compacte, grille discrète
- [x] Min/moyenne/max au-dessus du graphique, unités explicites

## §4 Allure et vitesse
- [x] Une seule carte, deux sélecteurs [Allure|Vitesse] + [Distance|Temps]
- [x] Allure par défaut, min/km, axe Y inversé (rapide en haut)
- [x] Vitesse km/h
- [x] Mêmes données valides + conversion mathématique correcte (pace ↔ speed)

## §5 Fréquence cardiaque
- [x] Carte indépendante : min/moy/max, courbe rouge
- [x] Sélection Distance/Temps, valeur bpm au point sélectionné
- [x] Curseur synchronisé

## §6 Zones cardiaques
- [x] Réorganisation complète : 4 lignes par zone (numéro+signification / bornes /
      barre+%/durée à droite)
- [x] Couleurs Z1 gris, Z2 bleu, Z3 vert, Z4 orange, Z5 rouge (tokens charte)
- [x] Les 5 zones affichées y compris à 0 %
- [x] Pourcentages sur le temps classifiable ; temps sans mesure affiché séparément
- [x] TRIMP conservé en pied de carte

## §7 Puissance P0
- [x] Audit complet documenté (autorisation, requête, condensés, unités, persistance,
      migration, affichage) → AUDIT-PUISANCE.md
- [x] Carte : min/moy/max W, courbe violette, axe Distance/Temps, valeur au curseur
- [x] Indisponibilité explicite quand HealthKit ne fournit rien (jamais inventé)

## §8 Cadence P0
- [x] Audit documenté (intervalles, pauses, condensés, doublons, sources concurrentes,
      cumulés vs incréments, données manquantes) → AUDIT-CADENCE.md
- [x] Dérivation robuste par fenêtres (pas/minute) : plus de division sur intervalle court
- [x] Fenêtres sans pas (pauses) → interruption de courbe, jamais zéro ni pic
- [x] Provenance mise à jour (fenêtres 60 s depuis les pas cumulés)
- [x] Comparaison avec Exercice d'Apple sur la même course (appareil)

## §9 Biomécanique
- [x] Carte Longueur de pas : deux courbes (longueur m + allure min/km)
- [x] Deux axes Y distincts (deux graphiques alignés), même axe X, même curseur
- [x] Les deux valeurs affichées au point sélectionné
- [x] Oscillation verticale, contact au sol, pas conservés

## §10 Altimétrie P0
- [x] D+/D−, alt min/max, alt départ/arrivée, profil, pentes (si données)
- [x] Priorité métadonnées HealthKit (déjà en v2 — vérifier sur données réelles)
- [x] Backfill des séances importées historiques (réimport métadonnées + séries,
      bump importerVersion, invalidation sidecar analyse)
- [x] Vérification données réelles course de 13 km (appareil)

## §11 Performances P0
- [x] Diagnostic « carte vide » documenté (séances sans série de distance)
- [x] Tableau compact : Km | Allure | FC | D+ | D− | Cadence | Puissance
- [x] Meilleur km, km le plus lent, dernier km partiel, régularité
- [x] Temps standards : 400 m, 800 m, 1 km, 1 mile, 3 km, 5 km, 10 km (+ demi si couvert)
- [x] Jamais au-delà de la distance totale HealthKit ; pas d'extrapolation

## §12 Météo
- [x] Lecture HKMetadataKeyWeatherTemperature / HKMetadataKeyWeatherHumidity
- [x] Complétion champ par champ via Open-Meteo même si une partie existe déjà
- [x] UV index ajouté (archive + forecast)
- [x] Marqueur de complétion (pas de re-requête à chaque ouverture)
- [x] Affichage : T°, ressenti, humidité, vent, rafales, direction, pression,
      précipitations, UV ; sources + dates ; jamais la météo actuelle

## §13 Filtres
- [x] Badges-ancres supprimés ; vrai sélecteur horizontal de filtres
- [x] Tous | Performance | Cardio | Parcours | Biomécanique | Altimétrie | Météo |
      Sommeil | Qualité
- [x] Tous par défaut ; un seul filtre actif ; masquage des cartes non concernées
- [x] Nouvel appui sur le filtre actif → Tous
- [x] Défilement repositionné au début du contenu filtré
- [x] Contenu et ordre internes des cartes inchangés
- [x] Style : capsules, 12–13 pt Dynamic Type, actif bleu/blanc, inactif secondaire/principal
- [x] Barre accessible pendant le défilement (fixe)

## §14 Validation
- [x] Tous les tests hôte existants + nouveaux tests verts (314/314, 55 suites —
      relance finale sur le code final, `.c04-hosttests-final.log`)
- [x] Compile iOS + watchOS Swift 6 strict (relance finale, `.c04-compile-final.log`
      exit 0)
- [x] Suite UI simulateur (clair/sombre) + captures (p15bis clair 620 s, p16 sombre
      601 s, 59 PNG/passe copiés immédiatement et inspectés, dont curseur + plein
      écran Liquid Glass)
- [ ] Déploiement iPhone physique : course 13 km réelle (splits, D+/D−, humidité,
      cadence vs Exercice, puissance absente explicitement) — device5 OK (binaire
      antérieur) ; device6 à finaliser sur le binaire final (écran verrouillé en
      cours de test_14, 13/20 passés avant blocage)
- [ ] 3 modes parcours + plein écran sur appareil — idem (nouvelle pilule Liquid
      Glass à valider sur le binaire final)
- [ ] Tous les filtres testés sur appareil — idem
- [ ] Tous les curseurs testés sur appareil — idem (drag FC + bascule d'axe Temps/
      Distance ajoutés à test_20)
- [x] Hypnogramme sur nuits renseignées — AUCUNE nuit significative ne précède la
      séance de référence sur l'appareil (données réelles) : états vides explicites
      vérifiés (comportement correct) ; tracé validé sur simulateur (fixtures).
      Limitation documentée dans VALIDATION.md §7
- [ ] Anciennes séances (pré-C02) vérifiées — device5 OK ; à confirmer device6
- [ ] Absence de crash (ouverture détail ×N, redémarrage) — device5 OK ; à confirmer
      device6
- [ ] Livrables project-management/ui/IW-UI-01-C04/ (RAPPORT, MODIFICATIONS, AUDIT-*,
      TESTS, VALIDATION, captures)
- [ ] Archive iWorkout-IW-UI-01-C04-review.zip (liste blanche, CONFIDENTIALITY_REVIEW=PASS)
- [ ] TASK_STATE.md + checkpoint.json à jour
- [ ] git diff final : périmètre respecté, pas de reformat parasite
