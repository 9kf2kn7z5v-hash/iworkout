# IW-01-C01 — Causes racines

Date : 20 décembre 2026. Appareils : iPhone 16 Pro (iOS 27.x) + Apple Watch Series 7
(watchOS 26.6.1). Niveaux de preuve indiqués par constat.

## CR-1 — Crash systématique au démarrage d'un exercice (P0)

**Statut : cause racine identifiée et corrigée.**

### Chaîne de faits

1. Trois rapports de crash récupérés directement de la montre
   (`devicectl device copy from --domain-type systemCrashLogs`) :
   `iWorkout-2026-12-20-135132.ips`, `-135149.ips`, `-135203.ips`
   (dossier `crashes/`). Mêmes signatures : `EXC_CRASH / SIGABRT / abort() called`,
   bundle `fr.***.iworkout.watchapp`, watchOS 26.6.1.
2. Symbolisation avec les binaires du build déployé le 20/12 13:45
   (UUIDs vérifiés : `iWorkout`, `iWorkout.debug.dylib`, `iWorkoutShared` —
   correspondance exacte avec les `usedImages` des rapports).
3. Pile de l'exception non rattrapée (des cadres internes vers l'externe) :

   ```
   HealthKit                                   (lève NSException)
   CoreFoundation / libobjc.A                  (création + throw de l'exception)
   iWorkoutShared  HealthKitWorkoutService.ingest_quantity        ← ligne 200
   iWorkoutShared  HealthKitWorkoutService.ingest_collected_data
   iWorkoutShared  HealthKitWorkoutService.workoutBuilder(_:didCollectDataOf:) (closure @MainActor)
   libswift_Concurrency                        (exécution du Task)
   → exception Objective-C non rattrapable dans du code Swift → SIGABRT
   ```

### Cause racine

`HealthKitWorkoutService.ingest_quantity` (fichier
`Shared/Engine/HealthKitWorkoutService.swift`, ancienne ligne 200) convertissait
la fréquence cardiaque vers l'unité « count » (`.count()`), alors que les
échantillons de FC collectés par `HKLiveWorkoutBuilder` sont stockés en
**count/min**. `HKQuantity.doubleValue(for:)` **lève une exception Objective-C**
(`NSInvalidArgumentException`) lorsque l'unité demandée est incompatible avec
l'unité réelle — et une exception ObjC traversant du code Swift n'est pas
rattrapable par `do/catch` : le processus est interrompu (`abort`).

Le crash est donc **systématique dès le premier lot de fréquence cardiaque** reçu
pendant une séance live (~5 s après le démarrage), quel que soit l'exercice.

### Preuve complémentaire (contenu du snapshot pré-crash)

Snapshot réel récupéré de la montre
(`watch-snapshot-pre-crash-20261220.json`, session `47A85A99…`, 3e tentative) :

- `startDate` 13:51:53, snapshot sauvegardé à 13:51:58 (cycle 5 s du moteur) ;
- 3 points GPS acceptés + 1 rejeté (localisation opérationnelle) ;
- batterie montre 15 %, zones cardiaques, schéma v2 : structure complète et valide ;
- **`heartRateSamples: []`** : aucun échantillon FC n'a pu être ingéré avant le
  crash (capture 13:51:59) — cohérent avec la pile symbolisée.

### Pourquoi la boucle de crash observée

Chaque relancement de l'app + nouveau « Démarrer » reproduisait le même chemin
(start → 1er lot FC → exception). Le bandeau de récupération apparaissait au
redémarrage car le snapshot de la tentative précédente restait sur le disque
(comportement conçu, pas un défaut) ; la boucle venait de la cause racine, pas du
mécanisme de récupération. La récupération elle-même ne lève pas d'exception
(décodage gardé, calculs purs, persistance `try?`).

### Vérifications demandées (issues)

- **Conversions d'unités** : bug FC confirmé ; énergie (kcal), distance (m),
  puissance (W), longueur de pas (m) : unités cibles compatibles avec les unités
  canoniques HealthKit — aucune autre incompatibilité.
- **HKWorkoutSession / HKLiveWorkoutBuilder** : cycle de vie correct (le crash est
  post-démarrage, pendant la collecte) ; échecs de collecte gérés par erreur Swift.
- **Autorisations HealthKit / CoreLocation** : voir rapport de diagnostic
  sur appareil (`VALIDATION-PHYSIQUE.md`).
- **WorkoutEngine / transitions d'état** : machine à états bornée
  (`WorkoutStateMachine.can_transition`), aucune transition illégale dans la pile.
- **Météo / localisation** : `fetch_weather` capture toutes les erreurs WeatherKit
  (aucun effet sur la séance) ; `LocationService.start()` sans appel risqué
  (autorisation refusée = simplement aucune position). L'indisponibilité de
  WeatherKit ne peut pas empêcher l'enregistrement d'une séance.

## CR-2 — Installation depuis l'application Watch bloquée à 99 % (P0)

**Statut : cause racine identifiée ; correction impossible en équipe gratuite
avec Xcode 27.3 — limitation documentée, contournement validé.**

### Chaîne de faits

1. Les 6 profils de provisioning locaux sont tous nommés
   « iOS Team Provisioning Profile » et portent `Platform: [iOS, xrOS, visionOS]`
   — **aucun ne contient watchOS**, y compris celui du bundle ID de l'app watch
   (`fr.***.iworkout.watchapp`). Tous expirent le 22/12/2026 (durée de vie 7 jours
   d'une équipe personnelle). *(DIRECT_CONFIGURATION)*
2. Le profil embarqué dans le bundle watch
   (`embedded.mobileprovision`, extrait et lu) est bien ce profil de plateforme
   iOS. *(DIRECT_CONFIGURATION)*
3. **Contre-factuel RefWatch** : projet de référence recréé
   (`/Users/mohamed/ref-watch`, cible watchOS pure, bundle ID neuf
   `fr.***.refwatch`, signature automatique). Résultat : Xcode 27.3 génère
   **également** un « iOS Team Provisioning Profile » de plateforme
   `[iOS, xrOS, visionOS]` pour ce bundle ID vierge, construit exclusivement en
   contexte watchOS. L'hypothèse H1 de la mission précédente (un target natif
   obtiendrait la plateforme watchOS même en équipe gratuite) est donc
   **réfutée** : la signature automatique d'équipe gratuite n'émet que des
   profils de plateforme iOS sous Xcode 27.3. *(DIRECT_IMPLEMENTATION)*
4. Le portail « Certificates, Identifiers & Profiles » est inaccessible aux
   comptes gratuits (vérifié 15/12) : aucun App ID watchOS ne peut être créé ni
   corrigé manuellement. *(DIRECT, mission précédente)*
5. **Cohérence des bundles** : le bundle embarqué dans l'app iPhone est
   **byte-identique** au bundle watch construit séparément (exécutable,
   Info.plist, framework, `_CodeSignature/CodeResources` — sommes SHA-256
   identiques). L'écart entre « installation directe devicectl OK » et
   « installation app Watch bloquée à 99 % » ne vient donc pas du contenu du
   bundle mais du **chemin d'installation** : l'installateur de l'app Watch
   applique une vérification de confiance/profil plus stricte que
   mobileinstallagent via devicectl. Les logs appconduitd de la mission
   précédente consignent le refus « App … is not trusted so it cannot be
   installed ». *(DIRECT + INFERRED pour le point exact de refus)*
6. **Re-test sur le build corrigé (20/12 ~14:35)** : après désinstallation de
   l'app de la montre (données déjà mirroirées sur l'iPhone), nouvelle tentative
   d'installation FRAÎCHE depuis l'app Watch : le cercle de progression atteint
   100 %, puis le bouton « Installer » réapparaît sans installation effective
   (vérifié : bundle absent de la montre). Le blocage persiste donc sur le
   build corrigé — cohérent : la cause est le profil de plateforme, inchangé
   par nos corrections. *(DIRECT)*
7. Journalisation système : `devicectl device sysdiagnose` ET `devicectl
   diagnose` sont défaillants dans cet environnement (CoreDeviceCLISupport.
   DiagnoseError 0, archives vides ; testés les deux autour de la
   reproduction) ; `log show/collect` sans option appareil. Le refus exact
   n'a pas pu être recapturé ; celui de la mission précédente (appconduitd :
   « App … is not trusted so it cannot be installed ») reste la référence.
   Alternative GUI documentée pour l'utilisateur : console Xcode de l'iPhone
   pendant une nouvelle tentative. *(DIRECT — limitation d'environnement)*

### Conséquence et issue

- L'installation **standard** (depuis l'app Watch sur l'iPhone) reste **bloquée**
  en équipe gratuite sous Xcode 27.3 : la seule solution durable est un compte
  développeur payant (profil de plateforme watchOS émis automatiquement).
- Contournement validé et documenté : installation directe Mac → montre via
  `./scripts/deploy-devices.sh install` (devicectl), fonctionnelle et reproductible.
- Conformément au mandat, l'installation standard n'est **pas** déclarée résolue.

## CR-3 — Historique des activités absent (P0)

**Statut : analyse du flux terminée ; deux défauts identifiés (dont un corrigé) ;
validation sur appareil en cours.**

### Défaut D3a — Doublons latents : `is_foreign_source` avec mauvais bundle ID

`HealthKitActivityReader.is_foreign_source` comparait le bundle ID source des
HKWorkout à `mainBundleID + ".watchkitapp.watchkit-extension"` — suffixe qui ne
correspond à **aucun** bundle du projet (l'app watch est en cible unique, bundle
`fr.***.iworkout.watchapp`). Conséquence : toute séance écrite par l'app watch
elle-même était classée « étrangère » et réimportée comme activité externe avec
un identifiant différent (UUID HealthKit ≠ UUID de séance) → **doublon** dans
l'historique iPhone (la déduplication par UUID de `merge_and_sort` ne pouvait
pas opérer). **Corrigé** : le suffixe attendu est désormais `.watchapp`.
*(DIRECT_SOURCE + correction testée par compilation ; validation physique en cours)*

### Défaut D3b — Séances iWorkout absentes de Santé (effet du crash)

Les séances écrasées par le crash CR-1 n'étaient jamais finalisées
(`finishWorkout` non appelé) : aucun HKWorkout iWorkout dans Santé, et la
synchronisation watch→iPhone n'avait pas de séance persistée à pousser.
L'historique iPhone ne pouvait afficher que (a) les séances synchronisées de la
montre et (b) les activités externes importées. Avec le crash CR-1 corrigé, les
séances se finalisent, s'enregistrent dans Santé et se synchronisent.

### Flux contrôlé (HealthKit → requête → import → persistance → affichage)

- **Autorisations** : types lus = FC, énergie active/basale, distance, puissance,
  longueur de pas, VO2max, HRV, respiration, SpO2, sommeil, workouts, routes de
  workout, date de naissance ; écriture = workouts. Justifications NSHealth*
  présentes dans les deux plists. Statuts réels lus sur appareil via le mode
  `--healthkit-diag` (rapport dans `VALIDATION-PHYSIQUE.md`).
- **Requête** : `HKSampleQueryDescriptor<HKWorkout>`, prédicat
  `HKSamplePredicate.workout(nil)` (toutes sources), tri startDate décroissant,
  limite 60 puis fenêtre 30 jours et plafond 20 — fenêtre et limites cohérentes
  avec l'affichage demandé ; aucune exclusion cachée.
- **Import** : automatique au démarrage (`start_sync` → `refresh_health_workouts`
  → `import_health_workouts`) + manuel (bouton « Importer Santé »). Idempotence
  par UUID HealthKit (`store.load(id:) == nil` avant écriture).
- **Persistance / affichage** : `SessionStore.load_all()` → `history_entries`
  (fusion triée, déduplication des activités déjà importées) → `HistoryListView`.
  Actualisation après import : `refresh_sessions()` appelé si `imported > 0` et
  après chaque réception de sync.
- **Watch** : historique = store local (règle des 20 séances : `trim_to(limit: 20)`
  à chaque persistance, testé par `SessionStoreTrimTests`). Architecture de sync
  inchangée (mandat respecté).

**Note de méthode** (mandat) : un résultat HealthKit vide ne prouve pas à lui
seul un refus d'autorisation de lecture — c'est précisément pourquoi le mode
diagnostic lit `authorizationStatus(for:)` type par type **et** exécute la
requête réelle, et consigne les deux dans le même rapport.

## CR-4 — Bandeau de récupération : défauts graphiques (complément)

**Statut : corrigé (défauts immédiats uniquement ; refonte réservée à IW-06).**

Bandeau `HomeView.recovery_banner` (watchOS) : titre `caption.bold()` sans
garantie d'une ligne et deux boutons `bordered`/`borderedProminent` de largeur
naturelle en `caption2` — sur écran Series 7, le duo de boutons pouvait dépasser
la largeur utile (chevauchement/troncature). Correction minimale :

- titre : `lineLimit(1)` + `minimumScaleFactor(0.85)` + pleine largeur alignée
  gauche (échelle au lieu de troncature) ;
- boutons : libellés `Text` en `frame(maxWidth: .infinity)` → largeurs égales
  réparties sur toute la largeur, `lineLimit(1)` ;
- bandeau : `frame(maxWidth: .infinity)` + fond arrondi conservé ; le conteneur
  respecte les zones de sécurité (padding existant dans la NavigationStack,
  aucun débordement possible après la répartition des largeurs).
