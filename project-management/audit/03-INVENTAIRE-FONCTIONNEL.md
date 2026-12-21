# IW-00-AUDIT — 03 · Inventaire fonctionnel

Statuts : **opérationnelle** / **partielle** / **défaillante** / **absente**.
Base : lecture intégrale du code (DIRECT_SOURCE) + captures simulateur (20/12) +
missions précédentes (installations physiques vérifiées le 16/12).

## 1. Apple Watch (bundle `fr.belmokhtar.iworkout.watchapp`)

| # | Fonctionnalité | Fichier principal | Statut | Notes / conditions |
|---|---|---|---|---|
| W1 | Enregistrement de séance de course (HealthKit workout + GPS) | `WorkoutEngine`, `HealthKitWorkoutService` | Opérationnelle | Vérifiée sur Series 7 (16/12). Autorisation HealthKit requise |
| W2 | Écran live : chrono, distance, allure lissée, FC colorée par zone, puissance | `LiveWorkoutView` | Opérationnelle | 4 tuiles + grande distance ; indicateur précision GPS coloré |
| W3 | Pause / reprise / arrêt sur la montre | `LiveWorkoutView` → `WorkoutEngine` | Opérationnelle | |
| W4 | Boussole : cap lissé avec incertitude (cercle pointillé + « ≈ ») | `CompassService`, `HeadingTracker`, `LiveWorkoutView.compass_dial` | Opérationnelle | 2 Hz, α=0.4, staleness 3 s, dispersion 45°/6 s |
| W5 | Vent : flèche direction de déplacement (provenance+180°), vitesse, ancienneté | `WatchWeatherService`, `LiveWorkoutView.wind_section` | Opérationnelle | Jamais présenté comme actuel au-delà de 15 min |
| W6 | Carte du parcours en direct (76 pt, non zoomable) | `TrackMapView` | Opérationnelle | `allowsHitTesting(false)` : affichage seul |
| W7 | Récupération d'une séance interrompue (snapshot) | `HomeView.recovery_banner` | Opérationnelle | Boutons Récupérer / Abandonner |
| W8 | Historique des 20 dernières séances + détail réduit | `HistoryView`, `SessionDetailView` | Opérationnelle | Trim à la finalisation/récupération ; détail : stats, zones, carte, qualité GPS |
| W9 | Réception des réglages iPhone (zones, TRIMP, unités) | `SyncCoordinator` → `engine.apply_settings` | **Partielle** | ⚠️ Non restaurés au redémarrage de l'app watch : le moteur repart sur les **défauts** (`AppSettings()`) jusqu'à la prochaine modification iPhone — cf. §4 |
| W10 | Commandes pause/reprise/arrêt reçues de l'iPhone | `sync.on_command_received` | Opérationnelle | |
| W11 | Cadence affichée live sur la montre | — | **Absente** | Le README revendique la cadence live sur la montre ; la grille n'a que 4 tuiles (allure, moyenne, cardio, puissance). La cadence est transmise à l'iPhone via l'instantané. Commentaire de code obsolète dans `metrics_grid` |
| W12 | Unités impériales sur la montre | `LiveWorkoutView` | **Défaillante** | L'affichage live utilise `Formatters.pace_string` sans `unitSystem` → toujours métrique, même si l'iPhone est configuré en impérial |
| W13 | Médias pendant la séance (événements Now Playing) | `WorkoutEngine.poll_media` | **Défaillante de fait** | `MPNowPlayingInfoCenter` ne reflète que ce que l'app elle-même pose ; iWorkout n'en pose jamais → événements **toujours vides**. Fonction câblée mais inerte |
| W14 | Détection de capteurs externes / modèle d'iPhone / version OS iPhone | `WorkoutEngine.make_device_info` | Absente (limitation OS) | `externalSensorsDetected` = false constant ; `phoneModel`/`phoneOSVersion` = nil permanent (API non exposées sur watchOS) — documenté en code |
| W15 | Batterie iPhone dans la séance | — | Absente | `phoneBatteryStart/End` toujours nil (initialisateur) ; la batterie iPhone n'existe qu'en live iPhone |

## 2. iPhone (bundle `fr.belmokhtar.iworkout`)

| # | Fonctionnalité | Fichier principal | Statut | Notes / conditions |
|---|---|---|---|---|
| I1 | Onglet Course — suivi live distant (~5 s) : grandes métriques, 11 cellules, carte, statut synchro | `RunTabView.live_view` | Opérationnelle | Dépendante de la montre (instantanés live) ; vitesse dérivée `3600/allure lissée` |
| I2 | Onglet Course — commandes pause/reprise/arrêt vers la montre | `PhoneAppModel.send_command` | Opérationnelle | Uniquement si un instantané live existe |
| I3 | Onglet Course — idle (info démarrage sur montre, 3 dernières séances, configuration) | `RunTabView.idle_view` | Opérationnelle | Capturé (screenshots/ios-01) |
| I4 | Historique unifié (séances iWorkout + activités Santé) | `HistoryListView`, `HistoryEntry.merge_and_sort` | Opérationnelle | Ligne par entrée, badge « interrompue », icône par type d'activité |
| I5 | Import Santé → séances iWorkout complètes (auto au démarrage + bouton manuel) | `HealthWorkoutImporter`, `PhoneAppModel.start_sync` | Opérationnelle | Idempotent par UUID HealthKit ; dédoublonnage dans l'historique ; 3 tests dédiés |
| I6 | Détail de séance (9 sections : résumé, performance, physiologie, biomécanique, parcours, environnement, technique, médias, récupération) | `SessionDetailIOSView` | Opérationnelle | Capturé (screenshots/ios-02) ; note explicite quand la série de distance est dérivée du tracé (pré-v2) |
| I7 | Graphiques synchronisés (FC / allure-vitesse / cadence / puissance, curseur commun, axe temps\|distance) | `SynchronizedChartsView` | Opérationnelle | Fix crash `ClosedRange` invalides (16/12) ; décimation ≤ 1000 points |
| I8 | Export GPX / CSV / JSON (ShareLink) + recalcul manuel de l'analyse | `SessionExporters`, toolbar détail | Opérationnelle | Testé (SessionExportersTests) ; sheet non capturée (pas d'automatisation GUI — cf. 06) |
| I9 | Comparaison de deux séances (13 métriques + splits A/B/écart) | `SessionComparisonView` | Opérationnelle | Désactivée si < 2 séances ; non capturée (id.) |
| I10 | Détail des activités Santé importées (8 métriques cliquables, météo historique Open-Meteo, carte plein écran) | `HealthWorkoutDetailIOSView` | Opérationnelle | Météo archive avec valeurs par défaut masquées (cf. 04 §Météo archive) |
| I11 | Statistiques globales : agrégats, VO2max (réel ou « Non disponible »), records, temps standards, charge/régularité 7-28 j | `StatsView`, `FleetStats`, `FleetExtendedStats` | Opérationnelle | Capturé (screenshots/ios-03) ; calcul différé hors rendu initial |
| I12 | Réglages : 5 zones (bornes saisies, ordre croissant garanti), TRIMP (repos/max/sexe), unités métrique/impérial, recalcul des zones depuis l'âge Santé | `SettingsView` | Opérationnelle | Source de vérité ; persistance + push immédiat vers la montre |
| I13 | Récupération : nuit suivante (stades, FC/HRV/respiration/SpO2), baselines 7/28 nuits, bouton « Calculer la récupération » | `RecoveryService`, `HealthKitRecoveryReader` | Opérationnelle | Fenêtre [fin−2 h, fin+36 h] ; « tendances, jamais un diagnostic » |
| I14 | Mode démo simulateur `--demo-screen detail\|stats` | `LaunchArguments` | Opérationnelle | Inerte sans argument ; désactive la synchro au démarrage (captures déterministes) |
| I15 | Démarrage de séance depuis l'iPhone | — | Absente (par conception) | Architecture : l'enregistrement est sur la montre ; écran idle informatif |

## 3. Transverses

| # | Fonctionnalité | Statut | Notes |
|---|---|---|---|
| T1 | Synchronisation idempotente montre→iPhone (manifeste, fragments 500 Ko, accusés, conflits) | Opérationnelle | 14 tests protocole |
| T2 | Persistance JSON atomique (séances, sidecars, snapshot) | Opérationnelle | Testée (store, trim 20, sérialisation, schéma v1→v2) |
| T3 | Confidentialité : sans backend, données locales | Opérationnelle | Seule sortie réseau non Apple : Open-Meteo (météo archive, sans clé) |

## 4. Défauts et réserves fonctionnels consolidés

1. **Réglages non restaurés au redémarrage de la montre** (W9) : après redémarrage de
   l'app watch, une nouvelle séance enregistre les **zones par défaut** (120/140/158/172/220)
   et les filtres par défaut jusqu'à ce que l'utilisateur touche les réglages iPhone.
   Impact : temps par zone, index live et TRIMP par zone potentiellement calculés sur de
   mauvaises bornes, sans avertissement. **Risque moyen-élevé.**
2. **Section médias morte** (W13) : fonctionnalité fantôme occupant l'UI (état vide dédié).
3. **Unités impériales ignorées sur la montre** (W12) : divergence d'affichage
   montre/iPhone pour un même réglage.
4. **Écart README ↔ plists (localisation)** : le README annonce « localisation
   always-and-when-in-use (tracé en arrière-plan) » ; **aucune clé
   `NSLocation*UsageDescription`** dans aucun Info.plist (vérifié sources + bundle
   compilé). `LocationService` (instancié par `WorkoutEngine`) appelle
   `requestWhenInUseAuthorization()` : sur iOS, l'absence de la clé provoque un crash au
   moment de la demande (comportement standard Apple — INFERRED) ; sur watchOS, la
   localisation de la séance est portée par HealthKit et héritée de l'iPhone, et le
   fonctionnement réel est confirmé sur la Series 7. À corriger : soit la doc, soit les clés.
5. **Champs de schéma v2 morts** : `name`, `comment`, `intent` (aucun éditeur UI),
   `phoneBatteryStart/End`, `phoneModel/OSVersion`, `externalSensorsDetected` —
   persistés mais jamais remplis (affichage « indisponible »).
6. **Double définition de « meilleur km »** (tracé vs splits) — risque de confusion
   utilisateur (cf. 04 §3).
7. **Incohérence pré-v2** : `FleetRecords` consomme `distanceSamples` directement
   (sans repli dérivé GPS) alors que `FleetExtendedStats` passe par
   `DistanceSeriesResolver` → records potentiellement inconsistants selon la vue pour
   les séances antérieures au schéma v2.
