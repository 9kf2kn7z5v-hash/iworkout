# IW-01-C01 — Corrections appliquées

Date : 20 décembre 2026. Chaque correction est liée à sa cause racine
(`CAUSES-RACINES.md`). Noms de fichiers/classes cités pour identification ;
aucun extrait de code source dans ce document.

## C-1 — Crash montre au démarrage d'un exercice (CR-1)

**Fichiers touchés** : `Shared/Engine/HealthKitWorkoutService.swift`,
`Shared/Engine/HealthKitSafeUnits.swift` (nouveau),
`Tests/iWorkoutSharedTests/HealthKitSafeUnitsTests.swift` (nouveau),
`scripts/run-host-tests.sh`.

1. **Unité cible correcte** : la lecture de la fréquence cardiaque dans
   `ingest_quantity` utilise désormais l'unité count/min
   (`HKUnit.count().unitDivided(by: .minute())`) — la même convention que le
   reste du projet — au lieu de `.count()`.
2. **Garde de compatibilité systématique** : nouveau helper
   `HealthKitSafeUnits.double_value(_:in:)` utilisé pour les 6 conversions de
   `ingest_quantity` (FC, énergie, distance, puissance, longueur de pas,
   temps). Il vérifie la compatibilité d'unité avant la conversion
   (`is(compatibleWith:)` — nom Swift réel de l'API dans le SDK iOS 27 /
   watchOS 26) et renvoie `nil` avec un avertissement journalisé au lieu de
   lever l'exception Objective-C non rattrapable. Toute unité inattendue
   devient un échantillon ignoré, plus un crash.
3. **Tests de régression** : 5 tests couvrant le cas nominal count/min, la
   conversion count/s → bpm, le motif exact du crash (unité incompatible →
   `nil` sans exception), la quantité nulle, et la lecture directe kcal.

**Preuve** : compilation iOS + watchOS OK (Swift 6 strict) ; 224 tests hôte
+ 224 tests simulateur verts ; validation physique en cours (auto-test de
cycle de vie sur montre, voir `VALIDATION-PHYSIQUE.md`).

## C-2 — Protection anti-perte de séance (complément CR-1)

**Fichier touché** : `Shared/Engine/WorkoutEngine.swift`.

Au démarrage d'une nouvelle séance, le moteur persiste d'abord un snapshot
orphelin de la tentative précédente comme « interrompu »
(`recover_pending_snapshot()` avant `configure_new_session`) : un crash entre
deux séances ne laisse plus une session orpheline indéfinie dans le store,
et le bandeau de récupération ne propose plus de restaurer une séance déjà
classée.

## C-3 — Doublons d'historique (CR-3, défaut D3a)

**Fichier touché** : `iOS/HealthKitActivityReader.swift`.

`is_foreign_source` comparait le bundle ID source des HKWorkout à un suffixe
erroné (`.watchkitapp.watchkit-extension`) qui ne correspond à aucun bundle du
projet ; il est corrigé en `.watchapp` (bundle ID réel de l'app watch). Les
séances écrites par l'app elle-même ne sont plus réimportées comme activités
externes → plus de doublons dans l'historique iPhone.

## C-4 — Mode diagnostic HealthKit (CR-3, preuve sur appareil)

**Fichiers touchés** : `Shared/Engine/HealthKitDiagnostics.swift` (nouveau),
`iOS/iWorkoutApp.swift`, `Watch/WatchAppExtension/WatchApp.swift`.

Mode activé par l'argument de lancement `--healthkit-diag` (même pattern que
`--demo-screen` existant) **ou** par un marqueur fichier
`Application Support/iWorkout/run-healthkit-diag.flag` (consommé après
exécution). Le déclencheur fichier est nécessaire car les arguments de
lancement passés via `devicectl device process launch` ne sont pas transmis
aux apps watchOS (vérifié sur appareil : aucun effet, aucun stdout). Lecture
des statuts d'autorisation HealthKit type par type
(`authorizationStatus(for:)`), requête workouts réelle (fenêtre 30 jours,
plafond 60), statut de localisation ; rapport JSON écrit dans
Application Support/iWorkout/diagnostics-healthkit.json + print stdout.
Présent dans les deux apps (iPhone et Watch) pour vérifier l'historique des
deux côtés séparément, comme demandé par le mandat.

**Note de méthode** : le rapport distingue explicitement « autorisation refusée »
(statut) de « aucune donnée » (requête vide) — un résultat vide seul ne prouve
pas un refus d'autorisation.

## C-5 — Test automatique du cycle de vie sur montre (validation CR-1)

**Fichiers touchés** : `Watch/WatchAppExtension/AutoSessionTest.swift`
(nouveau), `Watch/WatchAppExtension/WatchApp.swift`.

Mode activé par l'argument de lancement `--auto-test-session` **ou** par un
marqueur fichier `Application Support/iWorkout/run-auto-test.flag` (consommé
après exécution — même raison que C-4). Démarre une vraie séance HealthKit
(10 s), pause (8 s), reprise (8 s), arrêt, puis écrit un rapport JSON
(Application Support/iWorkout/auto-test-report.json) avec l'état du moteur et
les métriques réellement acquises à chaque étape. Permet de valider la
correction du crash sur l'appareil physique sans interaction manuelle sur la
montre.

## C-6 — Bandeau de récupération : chevauchement/troncature (CR-4)

**Fichier touché** : `Watch/WatchAppExtension/HomeView.swift`.

Correction minimale des défauts graphiques sur écran Series 7 (refonte complète
réservée à IW-06) : titre du bandeau limité à une ligne avec échelle au lieu
de troncature ; les deux boutons reçoivent des largeurs égales réparties sur
toute la largeur utile (libellés `Text` pleine largeur) — fini le chevauchement
des boutons ; le conteneur occupe toute la largeur avec son fond arrondi
conservé et respecte les zones de sécurité de la NavigationStack.

## C-7 — Projet Xcode (nouveaux fichiers)

**Fichiers touchés** : `iWorkout.xcodeproj` (regénéré par xcodegen depuis
`project.yml`, sources en globes de répertoires — les nouveaux fichiers sont
inclus automatiquement) et `project.yml` (justifications localisation iOS +
watch, `UIBackgroundModes: location` watch, scheme watch avec
executable/macro-expansion explicites, `SKIP_INSTALL` cible watch).

## C-8 — Autonomie complète de la montre (complément 20/12, P0)

**Fichiers touchés** : `Shared/Store/AppSettingsStore.swift` (nouveau),
`Shared/Store/SyncedSessionTracker.swift` (nouveau),
`Shared/Engine/WorkoutEngine.swift`, `Shared/Store/SessionStore.swift`,
`Shared/Sync/SyncCoordinator.swift`, `Watch/WatchAppExtension/WatchApp.swift`.

1. **Réglages persistés localement** : les réglages reçus de l'iPhone
   (zones cardiaques, etc.) sont sauvegardés dans `AppSettingsStore` et
   rechargés à l'initialisation du moteur — la montre fonctionne sans lien
   iPhone.
2. **Trim protégé** : `trim_to(limit:protectedIDs:)` ne supprime que les
   séances déjà accusées réceptionnées par l'iPhone ; les séances en attente
   de transfert (non accusées) sont protégées — plus aucune perte de séance
   locale non synchronisée, même au-delà de 20 séances.
3. **Accusés de réception** : nouveau type d'enveloppe `sessionAck` dans la
   synchro (persisté par `SyncedSessionTracker`) ; activation du lien
   WC → republication du manifeste + actualisation de l'historique
   (synchronisation différée au retour du téléphone).
4. **GPS en arrière-plan** : `UIBackgroundModes: location` + justification
   localisation dans les plists (tracé continu écran verrouillé).

**Preuve** : tests dédiés (AppSettingsStore, SyncedSessionTracker, trim
protégé — 16 nouveaux tests) ; recette physique Series 7 en cours
(`RECETTE-SERIES-7.md`).

## C-9 — Historique Apple Watch (complément 20/12, P0)

**Fichiers touchés** : `Watch/WatchAppExtension/WatchHistoryProvider.swift`
(nouveau), `Watch/WatchAppExtension/HealthWorkoutDetailView.swift` (nouveau),
`Watch/WatchAppExtension/HistoryView.swift`, `Shared/Store/HistoryCacheStore.swift`
(nouveau), `Shared/Models/HistoryEntry.swift` (fusion `merge_watch_history`),
`Shared/Models/RunningSession.swift` (`healthKitUUID` rempli à la finalisation),
`Shared/Engine/HealthKitAuthorization.swift` (lecture workouts seule).

1. **Requête HealthKit toutes sources** : les courses à pied les plus récentes
   (toutes applications confondues, marge ×3 puis filtre « course » en Swift —
   le prédicat activityType n'est pas exposé sur watchOS), top 20 après fusion
   avec les séances locales.
2. **Dédoublonnage double clé** : par UUID HealthKit (rempli à la finalisation
   de la séance) ET par identifiant de séance — une séance iWorkout n'apparaît
   qu'une fois, même si sa copie Santé existe.
3. **Cache persistant hors ligne** (`HistoryCacheStore`) : consultation
   garantie sans réseau/iPhone ; date de dernière actualisation affichée
   (mention « · cache » en repli).
4. **Actualisations ciblées** : lancement, retour au premier plan
   (scenePhase), après chaque séance, activation du lien WC ; HKObserverQuery
   pour les nouvelles activités (livraison en arrière-plan = entitlement
   payant indisponible en équipe gratuite → tentée avec repli sûr, documenté).

**Preuve** : tests de fusion/dédoublonnage + cache (fichier corrompu → repli
sans crash) ; validation physique en cours (recette §1/§6).

## C-10 — Écran de course en direct (complément 20/12, P0)

**Fichiers touchés** : `Watch/WatchAppExtension/LiveWorkoutView.swift`
(refonte en 4 pages), `Watch/WatchAppExtension/HomeView.swift` (navigation
automatique), `Shared/Models/LiveMetrics.swift` (cadence, calories actives,
dénivelé positif, état réseau), `Shared/Engine/WorkoutEngine.swift`
(cumul dénivelé deadband 2 m cohérent avec ElevationAnalyzer, cadence,
calories).

1. **Navigation automatique** : dès confirmation du démarrage par HealthKit,
   l'écran live s'affiche en plein écran (plus de bouton intermédiaire
   « Séance en cours ») ; réapparition à la réouverture si la séance est
   active ou en état terminal.
2. **4 pages paginées** : Course (chrono, distance, allure lissée, cardio
   coloré par zone, moyenne), Performance (puissance, cadence, calories,
   dénivelé), Navigation (carte + tracé, boussole avec fiabilité, météo,
   mention « Sans réseau : tracé local sans fond de carte »), Commandes
   (pause/reprise, **arrêt avec confirmation explicite**).
3. **Honnêteté des données** : « — » quand une valeur est indisponible
   (jamais de valeur inventée) ; métriques aux fréquences réelles des
   capteurs ; chiffres monospacés.

**Preuve** : compilation + tests verts ; validation physique en cours
(recette §2–§4). Le défaut signalé utilisateur (« pas de boutons pour
arrêter », métriques manquantes, écran live non automatique) est corrigé.

## C-11 — Recette Series 7 + roadmap versionnée (complément 20/12)

**Fichiers touchés** : `ROADMAP.md` (nouveau, v1.0.1),
`project-management/deployment/corrective-01/RECETTE-SERIES-7.md` (nouveau).

Procédure de recette complète (iPhone éteint, Wi-Fi de la montre coupé) :
historique hors ligne, écran live automatique + 4 pages, enregistrement en
veille d'écran, pause/reprise/arrêt, persistance locale sans téléphone,
synchronisation après reconnexion sans perte ni doublon. La refonte graphique
générale reste réservée à IW-06 (v1.1) ; les corrections C02 (signature) sont
gelées et non modifiées (vérifié au diff).

## Ce qui n'a PAS été modifié (périmètre)

- Architecture de synchronisation watch→iPhone (inchangée, mandat respecté).
- Machine à états `WorkoutStateMachine` (bornée, aucune transition illégale).
- Gestion météo/localisation (déjà sûres : erreurs capturées, sans effet sur
  la séance).
- Règle des 20 séances côté Watch (`trim_to(limit: 20)` conservée).
- Aucune donnée utilisateur supprimée ; aucune désinstallation.
