# Checklist IW-01-C01 — exigences (persistante, mise à jour après chaque étape)

## 1. Crash Watch (P0)

- [x] Récupérer le rapport de crash réel depuis la montre (3 .ips du 20/12 13:51–13:52).
- [x] Symboliquer avec les binaires du build déployé (UUIDs vérifiés : iWorkout, iWorkout.debug.dylib, iWorkoutShared).
- [x] Identifier la ligne et la cause racine : `HealthKitWorkoutService.ingest_quantity` l.200,
      `.doubleValue(for: .count())` sur FC en count/min → NSException ObjC non rattrapable → SIGABRT.
- [x] Vérifier les conversions d'unités HealthKit (FC : bug confirmé ; énergie/distance/puissance/pas : unités cohérentes).
- [x] Vérifier les autorisations HealthKit et CoreLocation sur appareil (statuts réels) :
      diagnostic sur les deux apps — reads capteurs « denied » (les 2), localisation authorizedWhenInUse,
      lecture workouts OPÉRATIONNELLE (60 résultats iPhone / 14 watch).
- [x] Vérifier HKWorkoutSession/HKLiveWorkoutBuilder (cycle de vie OK ; le crash est post-démarrage, au 1er lot FC).
- [x] Vérifier WorkoutEngine et transitions d'état (machine bornée ; pas de transition illégale dans le crash).
- [x] Vérifier l'initialisation météo/localisation (WeatherKit : erreurs catchées, ne bloquent jamais la séance ;
      CoreLocation : aucun appel risqué au démarrage).
- [x] Corriger la cause racine (unité FC count/min + helper `HealthKitSafeUnits.double_value` avec
      garde `is(compatibleWith:)` sur les 6 conversions de `ingest_quantity`).
- [x] Tests de régression (5 tests : count/min nominal, count/s→bpm, incompatible→nil sans exception,
      nil→nil, kcal direct) — verts hôte ET simulateur.

## 2. Installation Watch (P0)

- [x] Blocage à 99 % : re-test sur le build corrigé (20/12 ~14:35, installation FRAÎCHE après
      désinstallation) → TOUJOURS BLOQUÉE (100 % puis retour au bouton « Installer », bundle absent).
      Journaux : sysdiagnose ET diagnose devicectl défaillants (DiagnoseError 0, archives vides) ;
      log show/collect sans option appareil → limitation d'environnement documentée ; alternative
      GUI Xcode console proposée. Refus de référence (mission préc.) : appconduitd « not trusted ».
- [x] Comparaison avec projet RefWatch natif (recréé dans /Users/mohamed/ref-watch, cible watchOS pure,
      bundle ID vierge) : Xcode 27.3 génère AUSSI un profil plateforme iOS en équipe gratuite → H1 réfutée.
- [x] Vérifier profils de provisioning : 6 profils locaux, TOUS plateforme [iOS, xrOS, visionOS], aucun watchOS.
      Le bundle embarqué est signé avec le profil iOS « fr.belmokhtar.iworkout.watchapp ».
- [x] Vérifier signatures (codesign --verify OK) et entitlements (healthkit présent, team correcte).
- [x] Distinguer installation directe devicectl (OK, reinstall en place du 20/12 ~14:25) vs installation
      app Watch (bloquée 99 %) — écart = chemin d'installation, pas le contenu (bundles byte-identiques).
- [x] Installation standard : cause identifiée (aucun profil plateforme watchOS possible en équipe
      gratuite sous Xcode 27.3) ; limitation documentée + contournement validé ; NON déclarée résolue.
- [x] Cohérence bundle installé directement vs bundle embarqué : exécutable, Info.plist, framework et
      CodeResources byte-identiques (SHA-256 comparés).

## 3. Historique des activités (P0)

- [x] iPhone : statuts d'autorisation HealthKit réels (par type) — un résultat vide ≠ refus :
      rapport diagnostics/iphone-diag.json (statuts + contenu de requête dans le même document).
- [x] iPhone : exécution réelle de la requête workouts (prédicat, fenêtre 30 j, limite) sur appareil :
      60 résultats (plafond), 60 dans la fenêtre ; relecture après auto-test : nouveau workout iWorkout présent.
- [x] Fix `is_foreign_source` : suffixe corrigé en `.watchapp` (bundle ID réel de l'app watch) —
      compilé ; validation physique (absence de doublons) en cours.
- [x] Watch : historique local opérationnel (2 séances persistées dans le store watch, règle des 20
      respectée ; affichage visuel EN ATTENTE confirmation utilisateur).
- [x] Import auto au démarrage + import manuel : flux vérifié en code ; état de données cohérent sur
      appareil (activités externes importées par UUID HK présentes, séances iWorkout non réimportées).
- [x] Absence de doublons CONFIRMÉE SUR APPAREIL : les 4 UUIDs HK des workouts iWorkout (dont celui de
      l'auto-test) sont absents du store local iPhone ; foreignCount passé de 57 → 56 après écriture
      (le nouveau workout est compté « propre »).

## 4. Complément — récupération de séance interrompue

- [x] Contenu du snapshot persisté avant crash : .in-progress.json réel récupéré de la montre
      (watch-snapshot-pre-crash-20261220.json : 3 pts GPS, heartRateSamples=[], batterie 15 %).
- [x] Récupération d'une séance interrompue VALIDÉE EN CONDITIONS RÉELLES : la séance manuelle de
      14:19 (interrompue par l'installation) a été classée « interrompu » par C-2 au démarrage de
      l'auto-test (7205F14C, isInterrupted=true, 67 s + 23 pts GPS + 1 échantillon FC conservés),
      puis synchronisée vers l'iPhone. L'abandon (bouton du bandeau) reste à confirmer visuellement.
- [x] Risque de boucle de crash : cause racine fixée → boucle cassée ; démarrage d'une nouvelle
      séance gère désormais le snapshot orphelin (C-2 : `recover_pending_snapshot()` avant
      `configure_new_session`).
- [x] Pertes ou duplications de séances : le snapshot n'est plus écrasé silencieusement au
      démarrage (classé « interrompu » d'abord).

## 5. Bandeau de récupération — défauts graphiques

- [x] Correction appliquée (C-6 : titre lineLimit+scale, boutons largeurs égales pleine largeur,
      conteneur pleine largeur) — validation visuelle sur montre en cours.
- (Refonte complète réservée à IW-06.)

## 6. Validation obligatoire

- [x] Suite de tests verte : 240 tests hôte macOS + 240 tests simulateur iPhone 17
      (TEST SUCCEEDED) — 224 initiaux + 16 du complément (historique, trim protégé,
      accusés, cache, réglages), dont les 5 tests de régression du crash FC.
- [x] Builds iOS + watchOS device réussis (BUILD SUCCEEDED x2), codesign --verify --deep --strict OK
      (les deux bundles) ; signature stable (seul le cdhash a changé, certificat inchangé →
      pas de re-confiance requise).
- [x] Physique : démarrage séance sans crash — auto-test complet (14:23, finalState=completed) +
      séance manuelle de 14:19 (67 s, aucun crash) ; le crash antérieur survenait ~5 s après le start.
- [x] Physique : métriques acquises — GPS opérationnel (23 pts / 67 s en porté, 7 pts en auto-test) ;
      FC collectée en porté (1 échantillon à 14:19 ; les crashes de 13:51 prouvaient déjà la collecte
      avant correction). FC nulle en auto-test = montre non portée (capteur optique), documenté.
- [x] Physique : pause, reprise, arrêt (auto-test : running → paused → running → completed, temps actif
      gelé/repris correctement).
- [x] Physique : enregistrement HealthKit — HKWorkout « iWorkout » 18,7 s du 20/12 13:23:11 UTC présent
      dans la requête réelle du diagnostic iPhone (B56C4F3F…).
- [x] Physique : persistance locale + synchronisation watch→iPhone — les 2 séances (221658D3 + 7205F14C)
      présentes dans les deux stores ; repli de republication du manifeste validé (sync effective au
      relancement après suspension).
- [ ] Physique : affichage des activités antérieures (iPhone + Watch) — données OK des deux côtés ;
      confirmation visuelle EN ATTENTE utilisateur (onglets Historique + bandeau de récupération).
- [x] Physique : installation depuis l'app Watch — TOUJOURS BLOQUÉE sur le build corrigé (re-test
      14:35 : 100 % puis retour au bouton, bundle absent) ; limitation documentée (équipe gratuite,
      Xcode 27.3, preuve RefWatch) + contournement devicectl validé + capture journaux impossible
      (outils défaillants, documenté) → NON déclarée résolue.

## 7. Livrables

- [ ] Dossier project-management/deployment/corrective-01/ (causes racines, corrections, tests, preuves, captures, limitations).
- [ ] Archive iWorkout-IW-01-C01-review.zip (liste blanche stricte, contrôle du contenu).
- [x] Mise à jour TASK_STATE.md + checkpoint.json (incluant le complément 20/12).
- [ ] Aucune donnée utilisateur supprimée ; aucune autre mission démarrée.

## 8. Autonomie complète Watch (P0 — complément 20/12)

- [x] Vérifier l'absence de prérequis WatchConnectivity au démarrage (aucun appel WC dans
      `start_session` ; la synchro est best-effort et indépendante du moteur).
- [ ] Acquisition/calcul intégralement sur la montre (moteur local ; à confirmer par la recette).
- [x] Persistance locale des réglages reçus de l'iPhone (`AppSettingsStore`, chargée à
      l'init du moteur, sauvegardée à chaque réception).
- [x] Synchronisation différée : manifeste republié à l'activation du lien WC
      (déjà présent) + actualisation de l'historique à l'activation.
- [x] Ne jamais supprimer une séance locale non synchronisée : `trim_to(limit:protectedIDs:)`
      ne supprime que les séances hors protection ; le tracker d'accusés
      (`SyncedSessionTracker`) est alimenté par les `sessionAck` reçus.
- [ ] Réseau/météo/fond de carte indisponibles → enregistrement non interrompu
      (météo catchée, carte MapKit sans tuiles = fond gris + tracé local ; à confirmer physiquement).

## 9. Historique Apple Watch (P0 — complément 20/12)

- [x] Requête HealthKit workouts course, toutes sources (pas de filtre iWorkout),
      tri date décroissante (limite requête 40 → top 20 après fusion).
- [x] Fusion HK + locales, dédoublonnage par UUID HealthKit (`healthKitUUID` ajouté à
      `RunningSession` à la finalisation) et identifiant de séance (importations : id = UUID HK).
- [x] Cache persistant hors ligne (`HistoryCacheStore`) + affichage de la date de dernière
      actualisation ; repli cache si la requête HK échoue.
- [x] Actualisation : lancement, retour au premier plan (scenePhase), après une séance
      (`on_session_persisted`), lors des synchronisations disponibles (activation WC).
- [x] Étude HKObserverQuery : API `queryDescriptors` disponible watchOS 8+ (cible 10) ;
      livraison en arrière-plan exige l'entitlement `com.apple.developer.healthkit.background-delivery`
      = compte payant uniquement (source : doc Apple + support Apple) → tentée avec repli sûr,
      limitation documentée ; l'observer déclenche aussi l'actualisation immédiate à la réouverture.
- [ ] Validation physique : 20 courses affichées hors ligne, date d'actualisation, absence de doublons.

## 10. Écran de course en direct (P0 — complément 20/12)

- [x] Défaut identifié : HomeView ne naviguait jamais automatiquement vers LiveWorkoutView
      (NavigationLink « Séance en cours » à action manuelle). Correction : affichage piloté
      par l'état du moteur (is_active / états terminaux) → écran live automatique dès
      confirmation HealthKit, réapparition à la réouverture si la séance est active.
- [x] 4 pages TabView paginé : Course / Performance / Navigation / Commandes.
- [x] Page 1 : chrono grands caractères, distance, allure lissée, cardio coloré par zone, allure moyenne.
- [x] Page 2 : puissance, cadence (`cadenceSpm` ajouté à LiveMetrics), calories actives
      (`activeEnergyKcal`), dénivelé positif (`elevationGainMeters`, deadband 2 m cohérent
      avec ElevationAnalyzer).
- [x] Page 3 : carte + tracé, boussole avec indicateur de fiabilité, vent/météo si dispo,
      mention « sans réseau » quand le chemin NWPath est insatisfait.
- [x] Page 4 : pause/reprise + arrêt avec confirmation explicite.
- [x] « — » pour les valeurs indisponibles ; chiffres monospacés ; SF Symbols.
- [ ] Validation physique : affichage/actualisation des métriques pendant la recette Series 7.

## 11. Recette Series 7 + roadmap (P0 — complément 20/12)

- [x] Exigences ajoutées à la roadmap versionnée (`ROADMAP.md`, v1.0.1).
- [x] Procédure de recette rédigée (`project-management/deployment/corrective-01/RECETTE-SERIES-7.md`).
- [ ] Recette exécutée sur appareil (iPhone éteint, réseau de la montre coupé) — utilisateur.
- [x] Refonte graphique générale NON commencée (réservée IW-06) ; corrections C02 non modifiées
      (vérifié au diff : aucun fichier C02 touché).
