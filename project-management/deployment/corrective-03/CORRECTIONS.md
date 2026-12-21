# IW-01-C03 — Corrections appliquées

Date : 20 décembre 2026. Révision de base : `bf5ad2c` (sauvegarde C01).
Noms de fichiers/classes cités pour identification ; aucun extrait de code
source dans ce document. Périmètre C02 (signature) gelé et non modifié.

## D-1 — Fiche de détail unifiée (même écran iWorkout + importées)

**Fichiers** : `Watch/WatchAppExtension/SessionDetailView.swift` (réécrit),
`Watch/WatchAppExtension/HealthWorkoutDetailView.swift` (supprimé),
`Watch/WatchAppExtension/HistoryView.swift`,
`Watch/WatchAppExtension/DetailComponents.swift` (nouveau).

- Une seule vue `SessionDetailView` pilotée par `HistoryEntry` remplace les deux
  vues distinctes (la vue sommaire des activités importées est supprimée).
- ScrollView verticale à sections distinctes : En-tête (date, source, distance en
  grand), Résumé, Allure, Cardio, Performance, Biomécanique, Altimétrie, Météo,
  Parcours.
- Composants réutilisables extraits : carte de section (icône SF Symbols + titre),
  tuile statistique, ligne libellé/valeur, légende de provenance, mentions
  « indisponible » et « en cours ». Chiffres monospacés, grille 2 colonnes,
  graphiques Swift Charts simplifiés (courbe FC décimée, profil altimétrique).
- Calibrage Series 7 41/45 mm : `lineLimit` + `minimumScaleFactor` maîtrisés sur
  tous les textes, colonnes flexibles égales, aucune superposition.

## D-2 — Modèle normalisé et présentateur pur (zéro duplication de calcul)

**Fichier** : `Shared/Models/SessionDetailData.swift` (nouveau).

- `SessionDetailFacts` : valeurs normalisées du détail (identité, résumé, allure,
  cardio + zones, splits + VO2max, biomécanique, altimétrie, météo + origine,
  tracé + précision GPS). Les données absentes restent nil et sont signalées.
- `SessionDetailPresenter` : fonctions pures testables qui construisent les faits
  depuis soit une séance iWorkout (+ analyse optionnelle), soit une activité
  importée (+ enrichissement optionnel). Réutilise exclusivement les calculateurs
  partagés existants (`TrackSeries`, `ElevationAnalyzer`, `SplitCalculator`,
  `ZoneCalculator`, `GPSMath`, `Formatters`) — aucune logique recalculée.
- Séances iWorkout : l'analyse (splits, altimétrie, meilleur km) provient du
  sidecar quand présent, sinon retombe sur les calculateurs partagés directs.
- Activités importées : splits calculés par le calculateur partagé appliqué à une
  série de distance synthétisée depuis le tracé ; meilleure allure km interpolée
  sur le tracé ; vitesse max dérivée des vitesses système cohérentes.

## D-3 — Cache persistant enrichi (détail hors ligne, rétrocompatible)

**Fichiers** : `Shared/Store/HistoryCacheStore.swift`,
`Watch/WatchAppExtension/WatchHistoryProvider.swift`.

- Le cache des 20 séances récentes porte désormais deux dictionnaires
  supplémentaires : enrichissements des activités importées (clé = identifiant
  d'activité) et analyses des séances (clé = UUID en chaîne).
- Décodage rétrocompatible : un cache v1 (sans ces clés) se charge avec des
  dictionnaires vides ; aucune donnée existante n'est perdue.
- L'actualisation de l'historique préserve les enrichissements/analyses des
  entrées encore présentes dans le top 20 (les clés orphelines sont élaguées).
- Le fournisseur de détail lit d'abord le cache (état de base immédiat, hors
  ligne) avant tout chargement progressif.

## D-4 — Enrichissement HealthKit directement sur la montre (hors ligne)

**Fichier** : `Watch/WatchAppExtension/HealthWorkoutEnricher.swift` (nouveau).

- Pour chaque activité importée, la montre relit sa base Santé locale : courbe de
  fréquence cardiaque sur la fenêtre de l'activité, tracé GPS enregistré sur la
  route de l'activité, précision GPS moyenne/pire (calculateur partagé de qualité
  GPS), et VO2max réellement enregistré.
- Toutes les conversions de quantités passent par la garde d'unités existante
  (`HealthKitSafeUnits`) — même discipline que le correctif de crash C01.
- Fonctionne sans réseau et sans iPhone (base Santé locale de la montre).

## D-5 — Enrichissement via l'iPhone quand disponible (sans l'exiger)

**Fichiers** : `Shared/Sync/SyncMessage.swift`, `Shared/Sync/SyncCoordinator.swift`,
`iOS/PhoneAppModel.swift`.

- Nouvelle paire de messages WatchConnectivity : demande d'analyse (montre →
  téléphone, liste d'identifiants de séances) et réponse d'analyse (téléphone →
  montre, sidecar encodé en base64, ou refus si séance inconnue côté téléphone).
- L'iPhone répond avec le sidecar de référence chargé ou calculé par le
  calculateur partagé — la montre met la réponse en cache et l'applique au détail
  affiché si c'est la bonne séance.
- Sans lien actif, la demande est ignorée et le repli local (calculateurs
  partagés exécutés sur la montre + cache) suffit : l'iPhone n'est jamais requis.

## D-6 — Chargement progressif sans ralentir l'historique

**Fichier** : `Watch/WatchAppExtension/SessionDetailProvider.swift` (nouveau).

- Fournisseur `@MainActor @Observable` : la fiche de base s'affiche immédiatement
  (données locales + cache) ; l'analyse, l'enrichissement Santé et la météo
  complètent ensuite les sections, avec placeholders « Analyse en cours… » /
  « Tracé en cours de chargement… » visibles.
- Aucun calcul d'analyse n'est déclenché au listing de l'historique (l'ouverture
  de la liste reste aussi rapide qu'avant) ; les résultats sont mis en cache pour
  la consultation suivante hors ligne.
- Réglages mémoïsés (une lecture fichier) avec invalidation explicite à la
  réception de nouveaux réglages depuis l'iPhone.

## D-7 — VO2max : uniquement une mesure réellement enregistrée

**Fichier** : `Shared/Metrics/VO2maxSelector.swift` (nouveau).

- Sélecteur pur : seuls les échantillons de VO2max dans la fenêtre ±120 s autour
  de l'instant de référence sont considérés, le plus proche gagne ; sinon nil.
- Séances iWorkout : valeur datée déjà conservée sur la séance. Activités
  importées : requête Santé sur la fenêtre (enrichissement D-4).
- Cas particulier honnête : une activité embarquant un VO2max sans date de
  mesure conservée l'affiche avec la mention « Date de mesure non conservée par
  la source » — jamais présenté comme une mesure datée. Aucune estimation.

## D-8 — Météo : observation enregistrée ou archive identifiée (jamais l'actuelle)

- Séances iWorkout : l'observation enregistrée pendant la séance la plus proche
  du début (origine affichée « Observation enregistrée pendant la séance »).
- À défaut, ou pour les activités importées : donnée historique Open-Meteo
  référencée à la date de la séance, affichée avec l'origine
  « Donnée historique Open-Meteo (archive) » et la date d'observation.
- Jamais la météo actuelle présentée à la place ; indisponibilité signalée
  explicitement (« Météo indisponible pour cette séance »).

## D-9 — Indisponibilités signalées et provenance documentée

- Toute donnée absente affiche « — » ou une mention explicite d'indisponibilité
  (courbe cardio, splits, altimétrie, biomécanique, météo, tracé, VO2max).
- Chaque section porte une légende de provenance distinguant mesures
  (HealthKit), calculs documentés (interpolation, distance/temps) et archives
  historiques (météo).

## D-10 — Contournement d'un bug du compilateur Xcode 27.3 (aperçus)

Le bloc d'aperçu développeur de la vue de détail (compilé uniquement sous
`CAN_PREVIEW`) contenait une liste de mutations dans le corps du macro
`#Preview` ; le compilateur Xcode 27.3 plantait alors avec « failed to produce
diagnostic for expression » (reproduit en compilation batch directe). La
construction de la séance fictive a été déplacée dans une fonction hors du macro.
Bug Swift signalé comme tel ; aucun impact sur le binaire livré (les aperçus ne
sont pas compilés en configuration Release ni en build device).
