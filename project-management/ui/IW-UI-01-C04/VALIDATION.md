# Validation (IW-UI-01-C04)

## 1. Compilation et builds

| Vérification | Résultat |
|---|---|
| Compile-check (framework iOS + watchOS, app iOS, extension watch, Swift 6 strict) | OK (exit 0) |
| Build app iOS, simulateur iPhone 17 (Debug) | OK |
| Tests hôte (baseline 294 tests / 53 suites verts) | **314 tests / 55 suites — tous verts** (20 nouveaux) |
| Suite UI `iWorkoutUITests` (20 tests) — binaire final (Liquid Glass utilisateur + curseur persistant) | **Clair : 20/20 passés, 620 s, 59 captures (p15bis). Sombre : 20/20 passés, 601 s, 59 captures (p16).** |
| Suite UI iPhone physique (binaire final) | **20/20 passés, 796 s** (`.c04-uitest-device5.log`) ; 3 échecs environnementaux sans cause applicative (device2, device4 : écran verrouillé pendant le build ; device6 : écran verrouillé en cours de test_14 après 13 tests passés — relance en cours sur le binaire final) |

Tests hôte ajoutés : `MetricChartSeriesTests` (nouveau : segments,
préparation des points, seuil adaptatif), `SessionAnalysisFingerprintTests`
(nouveau : empreinte sidecar, rétrocompatibilité, invalidation),
`SampleSeriesMathTests` (+4 : cadence fenêtrée, rebase T0),
`ArchiveWeatherServiceTests` (+3 : complétion champ par champ).

## 2. Sections §1–§13 — vérifications ciblées

| Section | Vérification | Preuve |
|---|---|---|
| §1 Résumé | Grille 2 colonnes alignée, FC moy/max côte à côte, puissance moy/max côte à côte, autres métriques conservées | Captures `c02_card_01_summary` (clair + sombre) ; puissance importée calculée (tests hôte importateur) |
| §2 Parcours | Miniature statique 210 pt coins 12 pt, tracé base jamais masqué, picker [Uni\|Allure\|FC], départ/arrivée visibles, appui → plein écran (zoom, recentrage, fermeture, mode conservé), repli hors connexion | Captures `c02_card_02*` + `c04_map_*` (clair + sombre) ; test_19 réel ; repli codé (DIRECT_SOURCE) |
| §3 Graphiques | IWMetricChart commun, axe [Distance\|Temps] global Distance par défaut, km cumulés réels 0→total, temps écoulé mm:ss/hh:mm:ss, curseur synchronisé, interruption aux trous, 160 pt, min/moy/max au-dessus, unités explicites (origine « 0 km ») | Captures `c04_axis_distance`, `c04_axis_temps`, `c04_cursor_fc` (règle + point + lecture synchronisés sur allure ET FC) ; test_18 (bascule d'axe + drag curseur) ; tests hôte `MetricChartSeriesTests` |
| §4 Allure/vitesse | Une carte, deux sélecteurs, allure min/km axe inversé, vitesse km/h, conversion exacte, provenance | Capture `c02_card_03_allure` ; `PaceSpeedSeries` (tests hôte) |
| §5 FC | Carte indépendante rouge, min/moy/max, valeur au curseur, curseur synchronisé | Capture `c02_card_04_fc` |
| §6 Zones | 4 lignes/zone, 5 couleurs charte, zones à 0 % affichées, % sur temps classifiable, TRIMP en pied | Capture `c02_card_05_zones` |
| §7 Puissance | Audit documenté, carte violette min/moy/max W, indisponibilité explicite | AUDIT-PUISANCE.md ; capture `c02_card_08_puissance` |
| §8 Cadence | Audit documenté, fenêtres 60 s anti-pic, pauses → interruption, provenance mise à jour | AUDIT-CADENCE.md ; capture `c02_card_07_cadence` (176 spm stable, plus de pic 351) ; tests hôte dédiés |
| §9 Biomécanique | Double graphique aligné (longueur m + allure min/km), même X/curseur, deux valeurs au point sélectionné | Capture `c02_card_09_biomecanique` |
| §10 Altimétrie | D+/D− priorité HealthKit, alt min/max, profil, pentes ; backfill v2 séances importées | Capture `c02_card_10_altimetrie` ; backfill (PhoneAppModel) + invalidation schéma v4 |
| §11 Performance | Tableau 7 colonnes, meilleur/lent/dernier km partiel/régularité, temps standards plafonnés à la distance réelle (400 m → 10 km + mile/3 km), jamais d'extrapolation | Capture `c02_card_06_performance` ; tests hôte temps standards |
| §12 Météo | Clés officielles HealthKit, complétion champ par champ Open-Meteo, UV, sources + dates, jamais la météo actuelle | Capture `c02_card_12_meteo` ; tests hôte complétion |
| §13 Filtres | Sélecteur horizontal 9 catégories, Tous par défaut, re-appui → Tous, barre fixe pendant le défilement, capsules 12–13 pt actif bleu/blanc, capsules hors écran accessibles | test_17 (Cardio, Météo HORS ÉCRAN, retours « Tous » dans les deux sens) ; captures `c04_filter_tous`, `c04_filter_cardio`, `c04_filter_meteo` |

## 3. Captures (simulateur, binaire final)

Dépôt : `project-management/ui/IW-UI-01-C04/captures/{clair,sombre}/`
(59 PNG chacune, revues image par image) :

- 18 captures des 15 cartes (`c02_card_01` → `c02_card_15`, dont 4 modes de
  la carte parcours) ;
- 6 captures du flux plein écran (`c04_map_fullscreen`,
  `c04_map_recentered`, `c04_map_closed` + 3 modes de la pilule flottante
  `c04_map_mode_parcours` / `c04_map_mode_allure` / `c04_map_mode_fc`) ;
- 2 captures de bascule d'axe (`c04_axis_distance`, `c04_axis_temps`) ;
- 1 capture du curseur (`c04_cursor_fc` : règle verticale + point sur le
  tracé + lecture abscisse/f(x), synchronisée sur les graphiques allure et
  FC) ;
- 3 captures de filtres (`c04_filter_tous`, `c04_filter_cardio`,
  `c04_filter_meteo` — capsule hors écran) ;
- 29 captures de non-régression (accueil, activités, détail complet/
  partiel, statistiques ×3, réglages, live, sections, détail Santé ×3,
  comparaison, impérial ×2, textes agrandis ×2, historique, probes allure
  ×3).

Aucune valeur inventée : tout état absent est signalé explicitement
(captures correspondantes en clair et sombre).

## 4. §2 Plein écran — test réel (test_19)

Après correction de la propagation des identifiants d'accessibilité
(MODIFICATIONS.md point 6), `test_19` exécute le flux réellement
(32,8 s, `.c04-uitest-t19e.log`). Le plein écran a été refondu en cours de
mission sur instruction de l'utilisateur puis affiné par lui dans Xcode
(pilule flottante Liquid Glass BAS, boutons icônes verre haut à droite —
voir MODIFICATIONS.md « Refonte du plein écran parcours ») ; `test_19`
adapté (assertion `isSelected` + 3 captures de modes) et passe sur ce
layout :

1. Défilement jusqu'à la carte parcours (miniature ET sélecteur atteignables) ;
2. Choix du mode **Allure** sur le sélecteur de la miniature
   (`route-mini-picker`) ;
3. Appui sur la zone de tracé (`route-mini`) → plein écran ouvert
   (`route-fullscreen`) ;
4. **Mode conservé** : bouton « Allure » de la pilule flottante sélectionné
   (`route-mode-pace`) — assertion `isSelected` ;
5. Captures des trois modes de la pilule (`c04_map_mode_parcours`,
   `c04_map_mode_allure`, `c04_map_mode_fc`) ;
6. Recentrage (`route-recenter`) + capture ; fermeture (`route-close`) +
   capture ; retour au détail avec le mode conservé sur la miniature.

Captures inspectées (6) : parcours complet coloré par allure (vert → rouge),
départ et arrivée (« Arrivée ») visibles, pilule translucide [Parcours |
Allure | FC] avec halo sur le mode actif, boutons verre recentrage/fermeture
haut à droite.

## 5. §14 Validation iPhone physique

Appareil : iPhone 16 Pro connecté (UDID masqué), données de santé réelles,
dont la course de référence « Course 13 km (référence C02) » de 12,5 km
(21/12, source watch). Passe finale : device5, 20/20 en 796 s
(`.c04-uitest-device5.log`) ; passe de référence antérieure : device3, 20/20
en 809 s. Deux échecs environnementaux sans test exécuté (device2, device4 :
écran verrouillé pendant le build).

| Cas | Résultat |
|---|---|
| Ouverture du détail de toutes les séances réelles (10) une à une | Aucune erreur, aucun crash (test_16, 64,1 s) |
| Détail complet de la course réelle par captures successives (8 positions) | Cartes alimentées : splits 7 colonnes, meilleur km surligné, D+/D− +180/−175 m, FC 142/155/168 bpm (865 échantillons), puissance réelle 203/236/267 W avec source, temps standards plafonnés à la distance HealthKit, cadence 176 spm stable, météo archivée complète (test_20, 253 s) |
| Plein écran parcours sur la vraie course : ouverture, pan natif, recentrage, fermeture, **10 cycles Uni→Allure→FC→Uni** | Carte vivante à chaque cycle, boucle GPS réelle zoomée/recentrée, mode conservé après fermeture (test_20 + test_19, 29,8 s ; captures `real_run_map_*`, `c04_map_closed`) |
| Tous les filtres appliqués sur la course réelle, dont capsules HORS ÉCRAN | Performance → balayage sur capsule → **Météo actuée** (barre défilée, contenu filtré Résumé + Météo archivée, capture `real_run_filter_meteo` inspectée) → retour « Tous » depuis la gauche ; Cardio vérifié (parcours masqué, FC visible) ; Sommeil vérifié (état vide explicite) (test_17, 45,9 s + test_20) |
| Sommeil / hypnogramme sur l'appareil | Pas d'épisode de sommeil significatif avant la séance de référence : états vides explicites (« Aucun épisode de sommeil significatif trouvé avant la séance », « La fenêtre de recherche de cette nuit n'est pas encore fermée ») + action « Recalculer cette nuit » — comportement correct, mais l'hypnogramme lui-même n'a PAS été observé sur données réelles (voir Limites) |
| Anciennes séances (pré-C02) | Ouvertes et rendues sans anomalie, y compris séance sans FC (messages explicites, tableau plafonné à 3 km) (test_16) |
| Zéro crash (ouverture ×N, redémarrage entre tests) | Aucun crash dans les logs des passes device3 et device5 |

Captures appareil : 67 PNG récupérés dans `.c04-device-shots/` (racine du
dépôt, **hors archive** — données Santé réelles, ajoutées au `.gitignore`).

## 6. Anomalie P0 de vérification — traçabilité

| Étape | Constat |
|---|---|
| Détection | test_19 passait en 164–193 s avec 24 swipes infructueux et AUCUNE capture du flux plein écran (logs p8/p7 et passe appareil n°1) |
| Diagnostic | Sondes UI successives : `route-mini` absent de l'arbre (la zone portait `card-parcours`) ; `route-fullscreen` se propageait au bandeau (sélecteur + boutons masqués) ; `buttons["Allure"]` global atteignait la carte allure/vitesse ; sélecteur mini hors écran au moment du tap |
| Correction | 3 volets (MODIFICATIONS.md point 6) : `headerAccessibilityID` (en-tête seul), `route-fullscreen` avant le `safeAreaInset`, identifiants dédiés `route-mini-picker`/`route-mode-picker` + zone de tracé regroupée en élément unique |
| Revalidation | test_19 réel 32,8 s + 3 captures ; suites p9/p10/p11 20/20 ; suite appareil sur binaire corrigé 20/20 |

## 7. Limites

- L'hypnogramme est validé sur simulateur (fixtures de démonstration,
  captures `c02_card_13_sommeil_precedent` / `c02_card_14_sommeil_suivant`
  en clair et sombre) ; sur l'appareil réel, aucune nuit significative ne
  précède la séance de référence : les cartes sommeil affichent l'état vide
  explicite prévu (comportement correct), mais le tracé d'hypnogramme n'a
  pas pu être observé sur données réelles.
- Le rendu du fond cartographique hors connexion est codé (repli sans fond,
  DIRECT_SOURCE) mais n'a pas été observé réseau coupé sur l'appareil.
- La comparaison cadence vs Exercice d'Apple sur la même course repose sur
  la plausibilité des valeurs capturées (AUDIT-CADENCE.md §comparaison) ;
  la méthode de dérivation est couverte par tests hôte.
- Les captures simulateur utilisent les fixtures de démonstration
  (données synthétiques déterministes) ; les captures appareil portent les
  données réelles et sont exclues de l'archive.
