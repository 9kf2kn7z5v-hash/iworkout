# TASK_STATE — iWorkout

Mémoire opérationnelle persistante. Mission en cours :
**IW-ACT-PAG** (pagination automatique / infinite scroll de l'onglet Activités
iPhone — 30 activités par page HealthKit, anticipation sur les 5 dernières
entrées, résumés en liste + détail à l'ouverture de la fiche, reset au
changement de filtre ; dossier de mission : `missions/iw-act-pag/`) — EN COURS,
commit de référence avant intervention **`3eb9d75`**. Avant ACT-PAG, mission en
cours :
**IW-UI-01-C04** (ergonomie et fiabilité du détail de séance iPhone — 14
sections : parcours statique MKMapSnapshotter, graphiques communs IWMetricChart,
cartes FC/zones/puissance/cadence/biomécanique/altimétrie/performance/météo,
filtres, audits HealthKit, validation iPhone physique course 13 km ; dossier de
mission : `missions/iw-ui-01-c04/`, livrables : `project-management/ui/IW-UI-01-C04/`)
— EN COURS (relance device6 en attente utilisateur). Dernière mission terminée avant C04 :
**IW-STABILITY-01** (stabilité iPhone — crash P0 détail de séance + audit
confiance développeur P1 ; dossier de mission : `missions/iw-stability-01/`,
livrables : `project-management/stability/IW-STABILITY-01/` + archive review)
— TERMINÉE, **sans commit** (non exigé par le mandat). P0 : débordement de
pile du thread principal au push du détail (body variadique géant instancié
depuis son nom manglé ~4,5 Ko) ; correction = découpage des 15 cartes en 3
sous-vues (`CardioRouteCards`/`MetricsCards`/`EnvironmentRecoveryCards` dans
`iOS/SessionDetailIOSView.swift`), reproduction exacte avant/après sur iPhone
(`test_15` crash → PASS ×3), suite UI complète appareil verte, tests hôte
294/294, builds iOS+watchOS Swift 6 strict OK, 3 mises à jour sur place sans
prompt + redémarrage complet avec historique réel intact (10/10 séances).
P1 : identité de signature strictement identique build trusté 15:13 vs build
19:12 (cdhash seul) ; re-confiance liée à l'absence de l'app sur l'iPhone
entre 15:13 et 19:12 (INFERRED — questions AUDIT-SIGNATURE.md §7 en attente
utilisateur) ; fait nouveau mesuré : chaque installation remplace le bundle
(nouvel UUID) et migre les données, confiance conservée (7 installs + reboot
testés). Nouveau : `scripts/review-archive.py` (archive de revue liste
blanche stricte + contrôle automatique). Mission précédente :
**IW-UI-01-C02** (refonte du détail de séance iPhone — 15 cartes, densification
IWTheme, exhaustivité HealthKit, splits/altimétrie/météo/sommeil, fix P0 tracé
carte ; dossier de mission : `missions/iw-ui-01-c02/`, livrables :
`project-management/ui/IW-UI-01-C02/` + archive review, commit de référence
`1fd1586` sur la branche `fix/iw-01-deploy-fix`) — TERMINÉE. Avant C02 :
**IW-UI-01-C01** (finitions ergonomiques, TERMINÉE, non commitée puis englobée
dans `1fd1586`), **IW-01-DEPLOY-FIX** (`missions/iw-01-deploy-fix/`) et
**IW-01-DEPLOYMENT** (`missions/iw-01-deployment/`) avec correctives C01/C02/C03.
Missions plus anciennes : `missions/iworkout-deploy/`, `missions/iworkout-v2-analysis/`,
`missions/iw-00-audit/`.

- **Dernière mise à jour** : 21 décembre 2026, ~18:30.
- **IW-ACT-PAG (pagination automatique onglet Activités, `missions/iw-act-pag/`, base `3eb9d75`) : TERMINÉE côté agent (recette appareil physique restante, non exigée par le mandat ; aucun commit final — non exigé).**
  Implémentation : `HealthKitActivityReader.fetch_activity_page(before:limit:)`
  (requête HealthKit paginée vraie : prédicat `startDate <= borne`, tri décroissant,
  `limit` serveur ; résumés = statistiques embarquées du HKWorkout, zéro requête
  complémentaire) ; `ActivityPage` (workouts/rawCount/nextCursor) ; logique pure
  partagée `ActivityPagination.apply_page` (Shared/Models/ActivityPagination.swift :
  dédoublonnage par UUID, arrêt sur page incomplète ou sans nouveauté) ;
  `PhoneAppModel` : état de pagination (curseur, IDs chargés, génération anti-course,
  garde anti-concurrence MainActor), `ensure_activities_first_page` /
  `load_next_activity_page` / `reset_activity_pagination` / `load_full_workout`
  (cache mémoire + relecture ciblée ±1 j existante) ; `import_health_workouts`
  passé async (détails complets lus avant conversion — séances importées jamais
  tronquées) ; `ActivitiesView` : trigger `onAppear` des cartes (5 dernières entrées
  filtrées affichées), indicateur discret en pied de liste pendant le chargement,
  reset au changement de filtre, LazyVStack conservée (position de scroll préservée) ;
  `HealthWorkoutDetailIOSView` : `workout` en @State, détail complet lu à l'ouverture
  (placeholder discret entre-temps), météo archivée chargée après les points GPS.
  Corrective de relecture : reset de pagination asynchrone piloté par l'accès Santé
  (état chargé conservé si refus/indisponible — aucune perte de liste).
  Vérifications : compile Swift 6 strict OK ; tests hôte 320/320 (6 nouveaux
  ActivityPaginationTests) ; suite UI simulateur iPhone 17 20/20 (607 s) puis
  relancée sur le binaire FINAL (corrective incluse) 20/20 (601 s), TEST SUCCEEDED.
  Livrable : `project-management/ui/IW-ACT-PAG/RAPPORT.md`. Recette appareil
  physique (historique HealthKit réel) restant utilisateur.
- **IW-UI-01-C04 (ergonomie et fiabilité du détail de séance iPhone, `missions/iw-ui-01-c04/`, base `d277d00` + diff IW-STABILITY-01 non commité) : EN COURS — phase de validation finale.**
  Implémentation des 14 sections terminée (framework partagé + UI iOS) :
  §2 miniature STATIQUE MKMapSnapshotter (RouteMapViews.swift, repli hors connexion,
  plein écran fullScreenCover avec recentrage) ; §3 IWMetricChart commun (axe global
  [Distance|Temps], curseur synchronisé, segments interrompus aux trous de mesure) ;
  §4–§9 cartes allure/vitesse, FC, zones (4 lignes/zone, 5 couleurs), puissance,
  cadence (fenêtres 60 s interpolées anti-pic), biomécanique (double graphique aligné) ;
  §10 backfill séances importées (importerVersion 2, dénivelé HK en priorité) ;
  §11 performance (tableau 7 colonnes, temps standards plafonnés, mile/3 km) ;
  §12 météo (complétion champ par champ, clés officielles HealthKit, UV) ;
  §13 filtres horizontaux (9 catégories, re-appui → Tous). Tests hôte 314/314 verts.
  **Corrections trouvées pendant la validation** :
  (1) crash P0 Charts (fgScale `range:` uniquement, domaine déduit) ;
  (2) cadence : rebase du compteur non nul à T0 (plus de pic 351 spm — série 176 stable)
  + seuil de rupture adaptatif en mode distance ;
  (3) **sidecar d'analyse obsolète** : empreinte SHA-256 de la séance source
  (`SessionAnalysis.sourceFingerprint`) + invalidation au chargement ;
  (4) origine d'axe « 0 m » → « 0 km » en mode Distance ;
  (5) **tests plein écran VIDE (P0)** : propagation des identifiants d'accessibilité
  SwiftUI (3 volets : `headerAccessibilityID`, `route-fullscreen` avant le
  safeAreaInset, identifiants dédiés `route-mini-picker`/`route-mode-picker` + zone
  de tracé regroupée) ; test_19 revalidé avec flux réel (32,8 s) ;
  (6) **balayage de la barre de filtres capté par la page verticale** (défaut de
  test) : un balayage posé sur le ScrollView de la barre ne défile pas (sonde UI :
  zéro déplacement, simulateur ET appareil) ; le helper de test balaye désormais
  sur une capsule visible dans le sens de la capsule cible ; test_17 étendu
  (Météo HORS ÉCRAN actuée, retours « Tous » dans les deux sens) passé sur
  simulateur et appareil. Aucun code applicatif modifié ;
  (7) **curseur effacé au relâchement du geste** : la sélection chartXSelection
  est éphémère (nil à la fin du geste ; un tap sans déplacement ne génère aucun
  événement) — IWMetricChart conserve désormais la dernière abscisse non nulle
  (lastSelectionX via onChange, remise à nil au changement d'axe) ; vérifié par
  journal des événements de sélection + captures c04_cursor_fc clair/sombre
  (règle + point + lecture synchronisés allure ET FC) ; tests : drag lent au
  centre du tracé après reveal_chart_card (carte entièrement dégagée de la barre
  de filtres fixe).
  **Validation** : compile iOS+watchOS Swift 6 strict OK (relance finale sur le
  code final, exit 0) ; tests hôte 314/314 (55 suites, relance finale) ;
  simulateur 20/20 clair (p15bis, 620 s) + 20/20 sombre (p16, 601 s) SUR LE
  BINAIRE FINAL (Liquid Glass + curseur), 59 captures/passe copiées immédiatement
  dans `captures/clair|sombre/` et inspectées ;
  iPhone physique : device3 20/20 (809 s) + device5 20/20 (796 s), 67 captures
  récupérées et inspectées (course réelle « Course 13 km (référence C02) » 12,5 km :
  FC 142/155/168 bpm 865 échantillons, splits 7 colonnes meilleur km surligné,
  D+/D− +180/−175 m source HK, puissance réelle 203/236/267 W avec source, temps
  standards plafonnés à la distance HealthKit, météo archivée complète, filtre Météo
  hors écran ACTUÉ, filtre Sommeil (état vide explicite), plein écran pan/recentrage/
  10 cycles/mode conservé, séance courte 3 km sans FC rendue sans anomalie) ;
  échecs environnementaux device2/device4 (écran verrouillé, 0 test exécuté) ;
  device6 INTERROMPU sur le binaire final : écran verrouillé en cours de test_14
  (13/20 passés avant blocage, « the device is locked ») — relance en attente de
  déverrouillage manuel par l'utilisateur.
  **Corrective carte plein écran (directive utilisateur 21/12 ~13:00, implémentée
  puis affinée par l'utilisateur dans Xcode — état final des fichiers = version
  utilisateur, préservée telle quelle)** : le sélecteur supérieur Uni/Allure/FC est
  remplacé par une barre
  flottante bas d'écran type Photos iOS 26 — capsule Liquid Glass centrée
  (`glassEffect(.regular, in: Capsule())` sous `#available(iOS 26.0, *)`, repli
  `.ultraThinMaterial` iOS 17), largeur ajustée au contenu, 8 pt au-dessus de la
  safe area inférieure, 3 boutons de largeur identique (icône SF Symbols au-dessus
  du libellé caption2 Dynamic Type), mode actif en halo accent animé
  (matchedGeometryEffect), boutons ronds recentrage + fermeture en haut à droite,
  position initiale `.region` explicite (cadrage/zoom conservés au changement de
  mode, tracé jamais masqué) ; « Uni » renommé « Parcours » partout dont miniature ;
  RouteMapViews.swift (TrackColorMode.label/symbol + FullscreenRouteMap) et
  ScreensUITests.swift alignés (boutons route-mode-none/pace/heartRate, trait
  isSelected, 3 captures c04_map_mode_*) ; compile Swift 6 strict OK.
  **Validation de la corrective** : p15 clair 20/20 (588,9 s) + p16 sombre 20/20
  (600,9 s) avec la barre flottante ; 6 captures inspectées (3 modes × clair/sombre)
  dans captures/clair|sombre/ ; incident : 1re p15 FAILED pour conflits de
  simulateur (tentatives solo parallèles + kills manuels de PIDs actifs) — aucune
  interférence depuis.
  **Restant** : relance device6 sur le binaire final (iPhone verrouillé — déverrouillage
  manuel requis par l'utilisateur) ; inspection des captures appareil (real_run_axis_temps,
  real_run_cursor_fc, plein écran pilule Liquid Glass) ; finalisation docs (RAPPORT Status/
  Validation, VALIDATION §5, checklist §14 items appareil) ; ce fichier + checkpoint
  finaux ; archive review (liste blanche) ; git diff final. Aucun commit exigé par le
  mandat.
- **IW-UI-01-C02 (refonte du détail de séance, `missions/iw-ui-01-c02/`, référence `1fd1586`) : TERMINÉE.**
  §1 tokens densifiés (heroValue 31 pt, cardValue 20 pt, sectionTitle 16 pt,
  labels 12/13 pt, paddings 12/14/8, arrondi 12, marginH 14) ; §2 15 cartes
  indépendantes (SessionDetailCards.swift, identifiants de capture card-*) ;
  §3/§5 lecture HealthKit étendue (runningSpeed, stepCount,
  runningGroundContactTime, runningVerticalOscillation, T° poignet ;
  métadonnées dénivelé/nom/commentaire/météo ; séries condensées gérées par
  SampleSeriesMath) ; importateur v1 (mapping complet, cadence dérivée,
  idempotence UUID) ; §4 ElevationAnalyzer v2 (priorité HK, elevationSource) ;
  §6 splits corrigés (total effectif = max(déclarée, fin de série)) ;
  §7 histogramme zones Z5→Z1 ; §8 ArchiveWeatherService réécrit (archive API +
  repli forecast, pression/précip, optionnels sans zéro fictif, persistance
  unique + provenance) ; §9 NightDetail × 2 nuits (hypnogramme, réveils,
  5 séries nocturnes) ; §10 fix P0 tracé carte (base toujours dessinée +
  segments colorés par horodatage + légende bornes ; corrections de validation :
  légende Uni, allowsHitTesting portée par la carte seule). Vérifications :
  compile-check Swift 6 strict OK ; build simulateur iPhone 17 OK ; tests hôte
  294/53 verts (baseline 271/52 + 23 nouveaux) ; suite UI 14/14 × 2 passes
  (clair/sombre), 43 captures/passe dont 18 dédiées aux 15 cartes + cycle
  Uni→Allure→FC→Uni. Livrables : `project-management/ui/IW-UI-01-C02/`
  (RAPPORT, MODIFICATIONS, AUDIT-HEALTHKIT, TESTS, VALIDATION, screenshots) +
  archive `project-management/iWorkout-IW-UI-01-C02-review.zip` (liste blanche
  stricte, CONFIDENTIALITY_REVIEW=PASS). Commit de mission créé en fin de
  travail ; aucune autre mission démarrée.
- **IW-UI-01-C01 (finitions ergonomiques/graphiques iPhone, `missions/iw-ui-01-c01/`, base `0cf4260`) : TERMINÉE.**
  Corrections P0 prouvées (allure graphique vs résumé : formules des fixtures
  `1000/v` + formats min:s sur axes/chips/curseur + double conversion impériale
  du curseur ; message vide conditionné à `period_sessions.isEmpty`) ; refonte
  Accueil (grille 2×2 plate) / Activités (carte recomposée, distance 22 pt) /
  Détail (résumé principal, puces de navigation, tab bar masquée) /
  Statistiques (ordre imposé, VO2max en dernier) ; graphiques fiabilisés
  (stats sources avant décimation dans `iWorkoutShared`, domaine sans zéro
  forcé) ; mode démo sécurisé (`#if DEBUG` + arguments, fixture Santé Debug-only) ;
  271 tests hôte verts (259 + 12), suite UI 13/13 clair + sombre (50 captures
  inspectées), builds iOS + watchOS OK ; livrables
  `project-management/ui/IW-UI-01-C01/` + archive
  `project-management/iWorkout-IW-UI-01-C01-review.zip` (liste blanche,
  CONFIDENTIALITY_REVIEW=PASS) ; **aucun commit** (non exigé par le mandat ;
  diff à valider avant tout commit ultérieur).
- **IW-01-DEPLOY-FIX (démarrée ce jour)** : étapes 0–2 effectuées —
  sauvegarde = HEAD `9c12736` (arborescence propre), branche dédiée,
  inventaire environnement dans `installation-fix/01-ENVIRONNEMENT.md`
  (anomalies A1–A5, dont le doublon Watch/+PlugINS/ du produit iOS courant).
  Étape 3 en attente utilisateur (reproduction du clic Installer + capture
  Console.app côté montre et iPhone). Décision requise : identifiants du
  projet témoin natif (étape 4) au regard du quota App IDs de l'équipe
  gratuite (~7 IDs utilisés sur 10/an estimés).
- **Sauvegarde C01 (20/12)** : l'état complet de la corrective C01 (code + docs +
  preuves) est commité sur la révision identifiée **`bf5ad2c`**, SANS prétendre que
  sa recette physique Series 7 est terminée (en attente utilisateur ; l'archive
  corrective-01 reste à produire). La corrective **IW-01-C03** (détail de séance
  Apple Watch enrichi) démarre depuis cette révision (dossier `missions/iw-01-c03/`).
- **Statut** : IW-01 phase 2 validée (builds + 219 tests verts, installations
  physiques OK) ; **corrective C02 terminée côté agent** : stabilité de signature
  vérifiée entre builds, aucune désinstallation dans le flux, 3 déploiements
  successifs sans re-approbation (statut provisoire : à refaire après
  stabilisation de C01 sur une révision identifiée) ; causes évitables de perte
  de confiance traitées (verrou anti-concurrence, identité de re-signature exacte,
  certificat A inutilisé à supprimer par l'utilisateur) ; validation utilisateur
  restante : confirmation des données conservées, observation du renouvellement
  de profils (22/12), H1/H2/H3, RefWatch.
- **Corrective C01 (session parallèle, `missions/iw-01-c01/`)** : corrections
  appliquées et compilées (crash FC count/min + garde d'unités, snapshot orphelin,
  doublons `.watchapp`, diagnostic `--healthkit-diag`/marqueurs fichier, auto-test,
  bandeau) ; 224 tests hôte + 224 simulateur verts ; builds device + codesign OK ;
  installation physique des deux apps OK ; **auto-test watch SANS CRASH** (cycle
  complet, séance persistée + HKWorkout écrit + sync iPhone validée) ; re-test
  installation app Watch : **toujours bloquée** (limitation équipe gratuite, non
  déclarée résolue) ; restant : confirmations visuelles utilisateur (historique,
  bandeau) + livrables/archive corrective-01.
- **Complément C01 « Autonomie Apple Watch et corrections fonctionnelles » (20/12)** :
  implémentation agent terminée et vérifiée (autonomie : persistance locale des réglages
  `AppSettingsStore` + trim protégé par accusés de réception `SyncedSessionTracker` ;
  historique : fusion HealthKit toutes sources + locales, dédoublonnage UUID/identifiant,
  cache hors ligne, actualisations ciblées + étude HKObserverQuery consignée ; écran live :
  affichage automatique plein écran piloté par l'état du moteur + 4 pages paginées ;
  recette Series 7 rédigée) ; 240 tests hôte + 240 simulateur verts ; builds device
  iOS + watchOS + signatures OK ; restant : validation physique Series 7 par l'utilisateur
  (iPhone éteint, `project-management/deployment/corrective-01/RECETTE-SERIES-7.md`)
  + archive corrective-01.
- **Corrective C03 (détail de séance Apple Watch, `missions/iw-01-c03/`, base `bf5ad2c`)** :
  implémentation terminée et vérifiée (vue unifiée pilotée par HistoryEntry + composants
  réutilisables ; présentateur pur sur calculateurs partagés ; cache enrichi rétrocompatible
  v1 ; enrichissement HealthKit local montre (FC, route, VO2max daté ±120 s, précision GPS) ;
  paire WC analysisRequest/analysisResponse avec repli local ; chargement progressif ;
  météo enregistrée ou archive identifiée ; indisponibilités signalées) ; 259 tests hôte +
  259 simulateur verts (19 nouveaux, 4 suites) ; builds device iOS + watchOS + codesign OK,
  signature stable (cdhash seul) ; périmètre C02 gelé non modifié ; livrables
  `project-management/deployment/corrective-03/` (CORRECTIONS, VALIDATION, RECETTE-SERIES-7,
  captures) + archive `project-management/iWorkout-IW-01-C03-review.zip` (contrôles PASS) ;
  **commit C03 : `8293724`** ; restant côté agent : aucun — en attente de la recette
  physique utilisateur (5 cas) et des captures dans `corrective-03/captures/`.

## État vérifié (IW-01)

- **Commit de référence** `981164f` : état applicatif complet (phase d'analyse v2 incluse)
  commité avant toute modification ; aucun secret ni artefact de compilation.
- **Corrections natives XcodeGen** (project.yml = source de vérité, plus de patch) :
  embarquement compagnon `PlugINS/` spec 13 (`copy: destination plugins`), scheme watch
  avec runnable/macro-expansion explicites, clés `NSLocationWhenInUseUsageDescription`
  (iOS + watch) + `UIBackgroundModes: location` (watch), `SKIP_INSTALL` cible watch.
- **Scripts consolidés** : `scripts/deploy-devices.sh` réécrit (check/build/install/all,
  détection d'appareils JSON sans UDID codé, retries, vérifs signatures/expiration/
  installation/lancement). Supprimés : `patch-watch-integration.py`, `install-watch.sh`,
  `Watch/WatchDonor/`. Conservé provisoirement : `post-process-ios-app.py` (tranché par
  le test H2 — détection du compagnon en layout natif).
- **Builds** : iOS + watchOS BUILD SUCCEEDED dans DerivedData neuve ; `codesign
  --verify --deep --strict` OK ; Swift 6 strict.
- **Tests** : 219/219 hôte + TEST SUCCEEDED simulateur iPhone 17.
- **Installations physiques 20/12** : iPhone OK, montre OK (seq 1272), lancement watch OK.
  Lancement iPhone refusé avant re-confiance développeur (comportement connu).
- **Capture clé** : `project-management/deployment/captures/iphone-20261220-etat-courant.png`
  — app Watch, liste « Apps » : iWorkout présent avec indicateur d'installation
  (compagnon détecté en layout natif PlugINS/, sans post-traitement).
- **WeatherKit** : entitlement impossible en équipe gratuite (erreur directe Xcode 27.3)
  → aucune météo live ; archive Open-Meteo pour l'historique. Résolution : compte payant.
- **Profils** : tous `[iOS, xrOS, visionOS]` sans watchOS, expiration 22/12/2026 (7 j)
  → cycle hebdomadaire de re-signature documenté.
- **Corrective C02 (20/12)** : 2 certificats « Apple Development » valides en
  keychain (Xcode signe avec le plus récent) ; outil `scripts/signing-fingerprint.py`
  (certificat réel lu dans la signature du binaire) ; builds 1↔2 stables
  (certificat/team/bundle/profils) ; 3 déploiements successifs `all` : mises à jour
  sur place + 6/6 lancements OK → **confiance conservée entre builds**, la
  re-confiance n'est déclenchée que par un changement d'identité de signature
  (livrative `corrective-02/IW-01-C02-APPROBATION-DEVELOPPEUR.md` §6 : causes
  évitables A1–A4 ; verrou anti-concurrence `.deploy-lock/` testé).

## En attente (retours utilisateur)

0. IW-STABILITY-01 (P1) : entre ~15:15 et ~19:12 le 20/12, l'app iWorkout a-t-elle
   été supprimée de l'écran d'accueil (ou réinstallée via Xcode ⌘R / autre
   outil) ? Une mise à jour iOS a-t-été installée sur cette fenêtre ? Quel
   moyen a servi à installer le build de 19:12 ? (AUDIT-SIGNATURE.md §7 —
   seule piste INFERRED restante de la mission.)
1. Fait (20/12, corrective C02) : re-confiance développeur iPhone effectuée —
   lancement OK dès le déploiement #1.
2. Confirmation des données conservées après les 3 déploiements C02
   (historique de séances intact sur l'iPhone).
3. Observation du 22/12 : renouvellement des profils (même certificat) — la
   confiance survit-elle ? (complète C02 §C6 ; le script signale le cas).
3b. Après stabilisation de C01 : refaire les 3 déploiements successifs C02 sur
   une révision applicative identifiée (validation finale E5).
3c. Suppression du certificat « Apple Development » A inutilisé (Xcode → Comptes)
   pour éliminer l'ambiguïté de signature (C02 §6 A1) — action utilisateur.
4. Détection/état du compagnon dans l'app Watch (B.3) — test H2.
5. Séance de test sur la montre : démarrage/pause/reprise/arrêt, prompt localisation,
   tracé GPS (C) — test H3.
6. Historique iPhone alimenté (import Santé) + absence de données WeatherKit (C.4).
7. ~~Projet de référence RefWatch~~ **FAIT (C01, 20/12)** : projet recréé dans
   `/Users/mohamed/ref-watch` (cible watchOS pure, bundle ID vierge) ; Xcode 27.3
   génère un profil plateforme `[iOS, xrOS, visionOS]` même pour ce bundle neuf →
   **H1 réfutée** : la signature automatique d'équipe gratuite n'émet que des
   profils iOS sous Xcode 27.3 (preuve DIRECT_IMPLEMENTATION, corrective-01 CR-2).

## Limitations connues (causes racines identifiées)

1. Installation FRAÎCHE depuis l'app Watch refusée en équipe gratuite (profil sans
   plateforme watchOS) — **re-confirmée sur le build corrigé C01 (20/12 ~14:35 :
   100 % puis retour au bouton « Installer », bundle absent de la montre)** ;
   cause racine définitive : aucun profil watchOS possible en gratuit sous Xcode
   27.3 (RefWatch) — contournement : `./scripts/deploy-devices.sh install`.
2. Profils 7 jours (re-signature hebdomadaire) ; re-confiance développeur uniquement
   au changement d'identité de signature (vérifié C02 : 3 déploiements sans
   re-approbation, statut provisoire) — comportement au renouvellement de profil
   à observer le 22/12.
3. Tunnel Mac↔montre instable : montre éveillée obligatoire, retry intégré au script.
4. WeatherKit indisponible en compte gratuit (entitlement refusé par Xcode).
5. Séances enregistrées avant le build 20/12 n'ont pas les nouvelles données brutes.

## Commandes fiables (résumé)

- Procédure unique : `./scripts/deploy-devices.sh all` (voir
  `project-management/deployment/PROCEDURE-INSTALLATION.md`).
- Vérif rapide : `bash scripts/compile-check.sh && bash scripts/run-host-tests.sh`
- Tests simulateur : `xcodebuild -project iWorkout.xcodeproj -scheme iWorkout
  -destination "platform=iOS Simulator,name=iPhone 17" -derivedDataPath .deploy-derived test`

## Règles projet (rappel AGENTS.md)

- Pas de ternaires (if/else explicites), accolades partout, snake_case pour les
  nouvelles fonctions, un seul return en fin de fonction, conditions positives.
- Diff minimal : ne jamais réécrire un fichier entier.
- Git : aucun push/reset/clean destructif ; commits uniquement à la demande ou
  lorsqu'ils sont exigés par la mission en cours.
- Réponses en français ; confidentialité des archives (masquage team IDs, UDID,
  préfixe de bundle).
