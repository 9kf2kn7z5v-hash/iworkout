# Checklist IW-01-C03 — exigences (persistante, mise à jour après chaque étape)

Révision de base : `bf5ad2c` (sauvegarde C01). C02 gelé : aucun fichier de
signature/équipes/schemes C02 ne doit être modifié.

## 0. Préalable obligatoire

- [x] C01 sauvegardé et commité sur une révision identifiée (`bf5ad2c`) SANS
      prétendre que sa recette physique est terminée (message explicite +
      référence consignée dans TASK_STATE.md et checkpoint C01).

## 1. Interface (fiche complète, ScrollView verticale, sections distinctes)

- [x] En-tête : date, source de la séance, distance en grand.
- [x] Résumé : durée active, allure moyenne, calories.
- [x] Allure : moyenne, meilleur km, vitesses moyenne et maximale.
- [x] Cardio : FC min/max/moyenne, graphique FC (Swift Charts), zones colorées.
- [x] Performance : splits kilométriques + VO2max.
- [x] Biomécanique : cadence, longueur de pas, puissance.
- [x] Altimétrie : dénivelés et altitudes.
- [x] Météo : température, ressenti, humidité, vent, rafales, direction,
      précipitations selon disponibilité.
- [x] Parcours : carte et tracé.
- [x] Composants réutilisables (carte de section, tuile statistique, ligne valeur),
      SF Symbols, cartes compactes, chiffres monospacés, grille 2 colonnes,
      graphiques Swift Charts simplifiés.
- [x] Dimensions Series 7 41/45 mm : aucun texte tronqué ni chevauchement
      (lineLimit/minimumScaleFactor maîtrisés, colonnes fixes) — confirmation
      visuelle finale par la recette physique.

## 2. Données

- [x] Même écran pour séances iWorkout et séances importées (vue unifiée pilotée
      par HistoryEntry ; l'ancien HealthWorkoutDetailView sommaire est remplacé).
- [x] Statistiques, échantillons et métadonnées HealthKit exploités (FC samples,
      route GPS, VO2max, précision GPS, statistiques embarquées du HKWorkout).
- [x] Calculateurs/formateurs partagés réutilisés (Formatters, TrackSeries,
      ElevationAnalyzer, SplitCalculator, SessionAnalysisCalculator,
      GPSQualityAssessor, ZoneCalculator) — aucune logique recalculée en local
      qui existe déjà dans le framework.
- [x] Aucune duplication de la logique de calcul de l'iPhone (l'analyse provient
      du sidecar partagé ou d'un calcul via SessionAnalysisCalculator commun ;
      enrichissement iPhone via WatchConnectivity quand disponible).
- [x] VO2max : uniquement une valeur effectivement enregistrée dans HealthKit,
      avec sa date de mesure (séance : vo2maxAtDate sinon requête HK ; activité
      importée : requête HK fenêtre ±120 s autour de la fin). Aucune estimation
      iWorkout. Indisponibilité signalée.
- [x] Météo : observations enregistrées pendant la séance (iWorkout) OU données
      historiques Open-Meteo identifiées comme telles (« archive ») ; JAMAIS la
      météo actuelle. Indisponibilité signalée.
- [x] Toute donnée indisponible signalée (« — » / « Indisponible »).
- [x] Distinction mesures / calculs / estimations documentées (légendes de
      provenance affichées par section : Mesures Santé / Calculé / Archive).

## 3. Autonomie et performances

- [x] Cache persistant des 20 séances récentes enrichi (enrichissements activités
      Santé + analyses de séances dans HistoryCache ; rétrocompatible v1 — test
      HistoryCacheCompatTests).
- [x] Consultation des détails hors ligne (cache seul, sans HK ni réseau — état de
      base immédiat depuis le cache avant tout chargement).
- [x] Enrichissement via l'iPhone quand disponible (nouvelle paire de messages WC
      analysisRequest/analysisResponse ; iPhone = calculateur de référence) SANS
      l'exiger (repli : calcul local via calculateurs partagés + cache — tests
      AnalysisSyncProtocolTests).
- [x] Chargement progressif : fiche de base immédiate, sections analyse/enrichie
      complétées ensuite ; état « en cours » visible.
- [x] Ouverture de l'historique non ralentie (aucun calcul d'analyse au listing).
- [x] Séances non synchronisées préservées (trim inchangé ; le détail n'écrit
      jamais les fichiers de séances, seulement le cache).

## 4. Validation

- [ ] Séances enregistrées avec iWorkout (tests hôte + simulateur OK ; capture
      physique EN ATTENTE utilisateur — `RECETTE-SERIES-7.md` cas 1).
- [ ] Séances enregistrées avec l'application Exercice d'Apple (activité Santé
      toutes sources : tests OK ; capture physique EN ATTENTE — cas 2).
- [ ] Séances importées depuis une autre application (tests OK ; capture physique
      EN ATTENTE — cas 3).
- [x] Données partielles (champs nil/vides : affichage signalé, pas de crash —
      test « Séance vide » du présentateur).
- [x] Consultation sans iPhone ni réseau (repli cache : tests hôte du repli +
      état de base immédiat ; confirmation physique EN ATTENTE — cas 5).
- [x] Tous les tests existants exécutés et verts (259 hôte + 259 simulateur).
- [x] Tests nouveaux ajoutés (présentation unifiée, sélection VO2max, compat
      cache, protocole analyse WC, origine météo — 4 suites, 19 tests).
- [x] Builds iOS + watchOS device OK + codesign --verify --deep --strict OK.
- [x] Recette physique (utilisateur) : procédure rédigée dans corrective-03/.
- [x] Rapports + captures dans project-management/deployment/corrective-03/
      (captures : aucun runtime simulateur watchOS sur la machine de build —
      voir `captures/README.md` ; captures physiques à déposer par l'utilisateur).
- [x] Archive iWorkout-IW-01-C03-review.zip (liste blanche stricte + contrôle
      automatique du contenu : aucun code source, aucun secret, masquage
      team ID/UDID/préfixe bundle — 9 documents, contrôles 1/2/3 PASS).
- [x] Corrections de signature C02 non modifiées (vérification au diff).
- [x] Aucune autre mission démarrée.
