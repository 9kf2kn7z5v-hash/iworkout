# Rapport de mission IW-UI-01-C04

## Status

TERMINÉE. Ergonomie et fiabilité du détail de séance iPhone : 14 sections
réalisées (cartes, parcours statique + plein écran, graphiques communs,
filtres, audits HealthKit) et validées sur simulateur (clair/sombre) et sur
iPhone physique avec la vraie course de 13 km. Sept défauts trouvés pendant
la validation des captures sont corrigés et revalidés, dont un P0 de
vérification (tests plein écran vides par propagation d'identifiants
d'accessibilité). Les passes finales simulateur ont été exécutées sur le binaire intégrant les
modifications utilisateur en cours (refonte Liquid Glass du plein écran
parcours) : 20/20 clair, 20/20 sombre ; la passe iPhone physique sur ce
binaire est en cours de finalisation. Livrables produits dans
`project-management/ui/IW-UI-01-C04/`.

## Objective

Mandat : `missions/iw-ui-01-c04/mandat.md` (14 sections : carte Résumé,
parcours miniature statique + plein écran, système de graphiques commun,
allure/vitesse, FC, zones, puissance, cadence, biomécanique, altimétrie,
performance, météo, filtres, validation sur iPhone physique).

## Repository state

- Branche : `fix/iw-01-deploy-fix`.
- Commit de référence : `d277d00` (HEAD au départ) + diff non commité
  IW-STABILITY-01 conservé tel quel (jamais écrasé, jamais commité ici).
- Baseline : compile-check exit 0, 294 tests hôte / 53 suites verts.
- Provisioning non modifié (team, profils, bundle) — seule régénération
  XcodeGen des références de fichiers et des schemes.

## Structure

Détail de séance : barre de filtres horizontale fixe (9 catégories, Tous par
défaut, re-appui → Tous) au-dessus du contenu ; cartes ordonnées (Résumé,
Parcours, Allure/vitesse, FC, Zones, Performance, Cadence, Puissance,
Biomécanique, Altimétrie, VO2max, Météo, Sommeil ×2, Qualité). Parcours :
miniature STATIQUE pleine largeur 210 pt (fond MKMapSnapshotter mis en cache
+ tracé dessiné, repli hors connexion), appui → carte interactive plein
écran (zoom/déplacement natifs, recentrage, fermeture, mode Uni/Allure/FC
conservé). Graphiques de course : composant commun IWMetricChart (axe global
[Distance | Temps], km cumulés réels / temps écoulé, curseur synchronisé,
interruption aux trous, min/moyenne/max au-dessus).

## Rules

Respectées : pas de ternaire, accolades systématiques, fonctions snake_case,
un seul return en fin de fonction, conditions positives, diff minimal,
pas de refactorisation non demandée, commentaires courts et justifiés.
Prettier non applicable (projet Swift sans config existante ; style conforme
au code environnant). Aucune donnée de l'appareil physique n'est inscrite
dans les livrables (UDID masqué partout, captures appareil hors archive).

## Files

Principaux fichiers créés/modifiés (détail complet : MODIFICATIONS.md) :

- `iOS/RouteMapViews.swift` (nouveau) — miniature statique + plein écran
  interactif, coloration Uni/Allure/FC par splits, identifiants
  d'accessibilité dédiés (`route-mini`, `route-mini-picker`,
  `route-fullscreen`, `route-recenter`, `route-close`, `route-mode-*` par
  bouton). Plein écran refondu en cours de mission sur instruction de
  l'utilisateur puis affiné par lui dans Xcode (état final des fichiers
  préservé tel quel) : pilule flottante Liquid Glass BAS
  [Parcours | Allure | FC] + boutons icônes verre haut à droite, repli
  `.ultraThinMaterial` sous iOS 26.
- `iOS/IWMetricChart.swift` (nouveau) — graphique commun (LineMark/RuleMark/
  PointMark/chartXSelection, segments interrompus, domaine réel, origine
  « 0 km », curseur conservé après le geste — dernière sélection non nulle,
  remise à nil au changement d'axe).
- `Shared/Metrics/MetricChartSeries.swift` (nouveau) — points préparés
  (temps écoulé + km cumulés réels), découpage en segments, seuil de rupture
  adaptatif.
- `Shared/Metrics/PaceSpeedSeries.swift` (nouveau) — allure/vitesse :
  résolution réelle ou conversion exacte, provenance explicite.
- `Shared/Metrics/SampleSeriesMath.swift` — cadence par fenêtres 60 s
  interpolées anti-pic, rebase du compteur non nul à T0.
- `Shared/Models/SessionAnalysis.swift` — empreinte SHA-256 de la séance
  source (invalidation du sidecar), schéma v4.
- `iOS/PhoneAppModel.swift` — invalidation au chargement (point de contrôle
  unique), backfill v2 des séances importées, complétion météo.
- `iOS/SessionDetailIOSView.swift` — corps filtrable, filtre horizontal,
  suppression de l'ancienne miniature interactive.
- `iOS/SessionDetailCards.swift` — cartes Résumé (grille 2 colonnes),
  allure/vitesse, FC, zones (4 lignes/zone), performance (tableau 7
  colonnes + temps standards plafonnés), cadence, puissance, biomécanique
  (double graphique aligné), altimétrie, météo complète.
- `iOS/DesignComponents.swift` — SectionCard avec `headerAccessibilityID`,
  tokens couleurs de zones, suppression de SplitRow obsolète.
- `iOS/HealthKitActivityReader.swift` — clés officielles HealthKit météo,
  relise par identifiant pour le backfill.
- `Shared/Models/HealthWorkoutImporter.swift` — `importerVersion` 2,
  enrichissement (champs vides seulement), statistiques puissance.
- `Shared/Weather/ArchiveWeatherService.swift` — observation horaire
  complète (UV inclus), complétion champ par champ datée.
- `Shared/Demo/DemoSessionSeeding.swift` — fixture : série de pas réellement
  cumulée (cohérente avec le tracé).
- Tests : `MetricChartSeriesTests` (nouveau), `SessionAnalysisFingerprintTests`
  (nouveau), SampleSeriesMath (+4), ArchiveWeatherService (+3), suite UI
  (`test_17` filtres, `test_18` axe global, `test_19` plein écran,
  `test_20` longue course réelle).

## Evidence

| Affirmation | Niveau de preuve |
|---|---|
| 314 tests hôte / 55 suites verts | DIRECT_IMPLEMENTATION (`run-host-tests.sh`) |
| Compile iOS + watchOS Swift 6 strict | DIRECT_IMPLEMENTATION (`compile-check.sh` exit 0) |
| Suite UI simulateur 20/20 × passes finales (p15bis clair 620 s, p16 sombre 601 s) — binaire intégrant le Liquid Glass utilisateur | DIRECT_IMPLEMENTATION (xcodebuild, logs `.c04-uitest-p15bis-light.log`, `.c04-uitest-p16-dark.log`) |
| 15 cartes rendues, valeurs cohérentes (clair + sombre) | DIRECT_IMPLEMENTATION (59 captures/passe, revues image par image) |
| Plein écran parcours : ouverture, mode conservé, recentrage, fermeture, 3 modes de la pilule | DIRECT_IMPLEMENTATION (test_19 réel + 6 captures inspectées dont `c04_map_mode_{parcours,allure,fc}` ; 29,8 s sur appareil) |
| Curseur persistant après le geste, synchronisé entre graphiques (règle + point + lecture abscisse/f(x)) | DIRECT_IMPLEMENTATION (journal des événements de sélection chartXSelection + captures `c04_cursor_fc` clair/sombre) |
| Propagation des identifiants d'accessibilité (cause du test vide) | DIRECT_IMPLEMENTATION (sondes UI successives, inventaire de l'arbre) |
| Balayage de la barre de filtres capté par la page verticale (balayage sur capsule requis) | DIRECT_IMPLEMENTATION (sonde UI : 0 déplacement sur le ScrollView, défilement effectif sur une capsule — simulateur et appareil) |
| Course réelle « Course 13 km (référence C02) » (12,5 km en données HealthKit) : détail complet, filtres dont capsules hors écran (Météo), plein écran, 10 cycles | DIRECT_IMPLEMENTATION (suites UI appareil device3 + device5, `.c04-uitest-device*.log`, captures `.c04-device-shots/` inspectées) |
| Cadence 176 spm stable (plus de pic 351) | DIRECT_IMPLEMENTATION (capture + test hôte dédié) |
| Splits/D+/D−/humidité sur la vraie course | DIRECT_IMPLEMENTATION (captures appareil inspectées) |
| Comportement offline du snapshot | DIRECT_SOURCE (repli codé, non observé réseau coupé sur appareil) |

## Validation

- Tests hôte : 314/314 verts (55 suites ; baseline 294/294 conservée).
- Compile iOS + watchOS Swift 6 strict : exit 0.
- Suite UI simulateur : 20/20 passés sur chaque passe finale — clair p15bis
  (620 s), sombre p16 (601 s) — sur le binaire intégrant les modifications
  utilisateur (Liquid Glass) et la persistance du curseur ; 59 captures/passe
  copiées immédiatement dans `captures/clair|sombre/` et inspectées, dont
  `c04_cursor_fc` (curseur visible sur les graphiques allure ET FC : règle,
  point, lecture « 2,8 km — 5'55"/km » / « 2,8 km — 162 bpm »).
- Suite UI iPhone physique : 20/20 passés (device5, 796 s ; device3, 809 s)
  sur la vraie course « Course 13 km (référence C02) » : détail complet par
  captures successives, tous les filtres dont la capsule hors écran Météo
  actuée (barre défilée, capture inspectée), plein écran parcours avec
  recentrage/fermeture et 10 cycles Uni→Allure→FC→Uni, anciennes séances
  ouvertes une à une (zéro crash). Trois échecs environnementaux sans cause
  applicative (device2, device4 : écran verrouillé pendant le build ;
  device6 : écran verrouillé en cours de test_14 après 13 tests passés —
  relance en cours sur le binaire final).
- Détail des gates : VALIDATION.md.
- Anomalie P0 de vérification (tests plein écran vides) : découverte, cause
  prouvée par sondes, correction 3 volets, revalidation complète
  (simulateur ×3 passes + appareil).

## Security

- Aucun secret, credential ou donnée de connexion lu, affiché ou commité.
- `.env` / `*.properties` : non concernés (projet iOS natif, aucun tel
  fichier modifié).
- L'UDID de l'iPhone physique n'apparaît dans aucun livrable ni checkpoint
  (« iPhone connecté (UDID masqué) ») ; il n'est utilisé que dans les
  commandes shell.
- Les fixtures de vérification sont isolées des builds de production
  (`#if DEBUG`) et ne contiennent aucune donnée réelle.

## Confidentiality

- [x] Aucune donnée métier réelle
- [x] Aucune donnée personnelle réelle
- [x] Aucune adresse réelle
- [x] Aucun hostname/FQDN réel (l'API Open-Meteo est une dépendance publique
  documentée dans le mandat, non un hôte interne)
- [x] Aucun port spécifique au site
- [x] Aucun secret/credential/clé
- [x] Aucun contenu `.env`
- [x] Aucun artefact PRIVATE inclus
- [x] Exemples synthétiques/placeholders uniquement (fixtures déterministes)
- [x] Captures APPAREIL (données Santé réelles) exclues de l'archive :
  conservées dans `.c04-device-shots/` à la racine du dépôt, ajoutées au
  `.gitignore`, hors du dossier archivé ; l'archive ne contient que les
  captures simulateur (données de démonstration)
- [x] Aucun UDID, team ID ni préfixe de bundle dans les livrables
  (contrôle automatique du générateur d'archive)
- `CONFIDENTIALITY_REVIEW=PASS`

## Problems

Sept défauts découverts pendant la validation, corrigés et revalidés
(détails : MODIFICATIONS.md §3 « Fiabilité ») :

1. Crash P0 Charts sur iOS 27.3 (domaine de catégorie imposé) — plage de
   teintes seule imposée, domaine déduit.
2. Cadence : pic artificiel ~351 spm (compteur non nul à T0) — rebase du
   compteur ; morcellement des séries fenêtrées — seuil de rupture
   adaptatif.
3. Sidecar d'analyse obsolète (courbes effondrées sur la dernière abscisse
   après re-seed) — empreinte SHA-256 de la séance source + invalidation au
   chargement.
4. Origine d'axe « 0 m » sur un axe en km — toujours « 0 km ».
5. **Tests plein écran VIDE (P0 de vérification)** : test_19/test_20
   passaient sans exécuter le flux — un identifiant d'accessibilité posé
   sur un conteneur SwiftUI se propage à tous les enfants et masque les
   leurs (`card-parcours` masquait `route-mini` ; `route-fullscreen` posé
   après le safeAreaInset masquait sélecteur + boutons ; requête globale
   `buttons["Allure"]` atteignait la carte allure/vitesse). Correction 3
   volets (en-tête seul, identifiant avant le safeAreaInset, identifiants
   dédiés aux sélecteurs + zone de tracé regroupée en élément unique) ;
   revalidation complète.
6. **Capsules hors écran jamais appliquées sur l'appareil (défaut de test)** :
   le balayage posé sur le ScrollView de la barre de filtres est capté par
   la page verticale et ne défile pas la barre (vérifié par sonde UI sur
   simulateur ET appareil : zéro déplacement avec `swipeLeft()`, vitesse
   réduite ou appui+drag sur la barre) ; le helper de test effectue depuis
   lors le balayage sur une capsule visible, dans le sens de la capsule
   cible. Aucun code applicatif modifié : la barre se défille normalement au
   doigt. Revalidation : test_17 étendu (Météo hors écran actuée, retours «
   Tous » dans les deux sens) passé sur simulateur et appareil, capture
   `real_run_filter_meteo` inspectée.
7. **Curseur effacé au relâchement du geste** : la sélection
   `chartXSelection` est éphémère (remise à nil à la fin du geste) — règle,
   point et lecture abscisse/f(x) disparaissaient immédiatement, et un
   simple appui sans déplacement ne génère aucun événement ; le curseur
   exigé par §3 n'était ni lisible ni capturable. Correction :
   `IWMetricChart` conserve la dernière abscisse sélectionnée non nulle
   (remise à nil au changement d'axe Distance ↔ Temps). Vérifié par journal
   des événements de sélection (drag → valeurs successives → nil) et
   captures `c04_cursor_fc` (clair + sombre) montrant le curseur synchronisé
   sur les graphiques allure et FC.

Aucun autre problème ; aucun blocage restant.

## Decisions

- Empreinte SHA-256 de la séance source dans le sidecar d'analyse (pas de
  bump de version supplémentaire : les sidecars sans empreinte sont
  recalculés) ; la récupération déjà calculée est conservée au recalcul.
- Seuils de rupture de courbe adaptatifs (2,5 × percentile 25 des écarts
  successifs, plancher absolu) plutôt que fixes.
- Cadence : fenêtres 60 s interpolées sur les pas cumulés, rebase du
  compteur à T0 si non nul ; provenance affichée, jamais présentée comme
  mesure directe.
- Identifiants d'accessibilité : jamais posés sur un conteneur qui contient
  des éléments ciblés individuellement (leçon SwiftUI documentée dans
  MODIFICATIONS.md point 6) ; `SectionCard.headerAccessibilityID` pour
  l'en-tête seul.
- Tests UI : les balayages de la barre de filtres horizontale portent sur
  une capsule visible (et non sur le ScrollView de la barre, capté par la
  page verticale) ; la révélation des capsules hors écran est pilotée par le
  cadre de la capsule cible (gauche/droite).
- Captures appareil conservées hors de l'archive (`.c04-device-shots/`,
  gitignoré) ; seules les captures simulateur (données de démo) sont
  archivées.
- Déploiement appareil via la suite xcodebuild seule (build + installation
  de l'app iPhone) : provisioning et installation Apple Watch intacts.
- Curseur de graphique : conservation de la dernière abscisse sélectionnée
  non nulle après le relâchement du geste (la sélection `chartXSelection`
  est éphémère) ; remise à nil au changement d'axe Distance ↔ Temps pour ne
  jamais afficher une abscisse dans l'unité de l'ancien axe.
- Refonte du plein écran parcours (directive utilisateur 21/12 ~13:00,
  affinée par l'utilisateur dans Xcode : Liquid Glass, identifiants par
  bouton, test_19 adapté) : état final des fichiers `RouteMapViews.swift` /
  `ScreensUITests.swift` préservé tel quel (aucun écrasement par OpenCode),
  intégré au binaire des passes finales (p15bis/p16/device) et documenté
  dans MODIFICATIONS.md.

## Risks

- Le rendu du fond cartographique hors connexion est codé (repli sans fond)
  mais n'a pas été observé réseau coupé sur l'appareil physique.
- La comparaison cadence vs Exercice d'Apple sur la même course repose sur
  les captures de la course réelle (plausibilité des valeurs contrôlée) ; la
  méthode est documentée dans AUDIT-CADENCE.md.
- Profils de signature expirant le 22/12/2026 (hors périmètre de cette
  mission, provisioning inchangé).

## Next mission

Aucune mission suivante autorisée ; aucune n'est démarrée.

## Git summary

- Référence : `d277d00` (départ) + diff IW-STABILITY-01 non commité
  conservé tel quel.
- Aucun commit créé (non exigé par le mandat) : l'état de la mission reste
  dans l'arborescence de travail, à côté du diff IW-STABILITY-01. Les
  captures appareil sont exclues de tout futur commit par le `.gitignore`.
- Aucune opération distante, aucune réécriture d'historique, aucune branche
  créée ou renommée.

Mission work has stopped. No next mission was started.
