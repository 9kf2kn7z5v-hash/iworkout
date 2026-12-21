# Roadmap iWorkout (versionnée)

Source de vérité des exigences par version. Chaque entrée référence sa mission.
Les exigences P0 bloquent la validation de leur version ; les P1/P2 ne la bloquent pas.

## v1.0 — État livré (mission IW-01, phase 2 validée le 20/12)

- Séance de course sur Apple Watch : HealthKit (FC, distance, calories, puissance, foulée),
  GPS filtré, boussole, pauses, snapshots de récupération.
- Synchronisation watch → iPhone (manifeste + fragments + accusés, idempotence par UUID).
- Historique iPhone (séances synchronisées + activités Santé importées).
- Builds iOS + watchOS signés, 219+ tests verts, déploiement physique vérifié.

## v1.0.1 — Correctives IW-01-C01 / IW-01-C02 / IW-01-C03 (en cours, 20/12)

### IW-01-C02 (signature)
- Stabilité de l'identité de signature entre builds (re-confiance développeur non requise
  au déploiement sur place) — livrable `project-management/deployment/corrective-02/`.
- **Périmètre gelé** : les corrections de signature C02 ne sont plus modifiées (mandat C01 du 20/12).

### IW-01-C01 (crash, installation, historique, autonomie)
- Crash Watch au 1er lot FC : unité count/min corrigée + conversions sûres
  (`HealthKitSafeUnits`), 5 tests de régression.
- Installation depuis l'app Watch bloquée à 99 % : cause identifiée (aucun profil
  plateforme watchOS en équipe gratuite) ; contournement `scripts/deploy-devices.sh install`
  ; limitation documentée, NON déclarée résolue.
- Doublons d'historique : suffixe `.watchapp` corrigé dans `is_foreign_source`.
- Bandeau de récupération : défauts graphiques Series 7 corrigés (C-6).

### IW-01-C01 — Autonomie et corrections fonctionnelles (complément 20/12)

P0 — Autonomie complète de la montre :
- Démarrage de séance sans iPhone, sans Wi-Fi, sans cellulaire (aucun prérequis
  WatchConnectivity) ; acquisition et calcul intégralement sur la montre.
- Persistance locale des réglages reçus de l'iPhone et des séances.
- Synchronisation différée au retour du téléphone (manifeste republié à l'activation).
- Aucune suppression de séance locale non synchronisée (le trim de 20 n'atteint que
  les séances accusées réceptionnées par l'iPhone).
- Indisponibilité réseau / météo / fond de carte : jamais d'interruption de l'enregistrement.

P0 — Historique Apple Watch :
- Les 20 courses à pied les plus récentes, toutes applications confondues (HealthKit,
  sans filtre sur l'application source iWorkout).
- Fusion séances HealthKit + séances locales, dédoublonnage par UUID HealthKit et
  identifiant de séance, tri par date décroissante.
- Cache persistant consultable hors ligne ; date de dernière actualisation affichée.
- Actualisation : lancement, retour au premier plan, après une séance, lors des
  synchronisations disponibles ; HKObserverQuery étudié pour l'arrière-plan
  (livraison en arrière-plan = entitlement payant, indisponible en équipe gratuite :
  actualisation immédiate à chaque réouverture + repli cache).
- La limite de 20 s'applique à l'historique consultable, jamais aux séances en attente
  de transfert.

P0 — Écran de course en direct :
- Correction du défaut de navigation : dès confirmation du démarrage par HealthKit,
  l'écran live s'affiche automatiquement en plein écran (plus de bouton intermédiaire
  « Session en cours ») ; réapparition automatique à la réouverture si la séance est active.
- Organisation en 4 pages (TabView paginé) : Course (chrono, distance, allure lissée,
  cardio coloré par zone, allure moyenne), Performance (puissance, cadence, calories
  actives, dénivelé), Navigation (carte + tracé, boussole avec fiabilité, vent/météo,
  tracé local sans fond hors réseau), Commandes (pause/reprise, arrêt avec confirmation).
- Valeurs alimentées par le moteur local aux fréquences réelles des capteurs ;
  « — » quand une donnée est indisponible ; SF Symbols, chiffres monospacés.

P0 — Recette physique Apple Watch Series 7 (iPhone éteint, réseau de la montre coupé) :
consultation des 20 dernières courses, démarrage, métriques, GPS, enregistrement en
veille d'écran, retour sur l'écran live, pause/reprise/arrêt, sauvegarde locale,
synchronisation après reconnexion, absence de perte ou duplication.
Procédure : `project-management/deployment/corrective-01/RECETTE-SERIES-7.md`.

### IW-01-C03 (détail de séance Apple Watch, 20/12)

P0 — Fiche de détail unifiée et complète (même écran séances iWorkout et
importées, toutes applications d'origine) :
- ScrollView verticale à sections distinctes : en-tête (date, source, distance en
  grand), résumé, allure, cardio (courbe + zones colorées), performance (splits km
  + VO2max), biomécanique, altimétrie, météo, parcours (carte + tracé) ; composants
  réutilisables, SF Symbols, chiffres monospacés, grille 2 colonnes, Swift Charts
  simplifiés, calibré Series 7 41/45 mm (aucun texte tronqué ni chevauchement).
- Données : mêmes sources que l'iPhone sans duplication de calcul (présentateur pur
  sur calculateurs partagés) ; enrichissement HealthKit directement sur la montre
  (FC, route, VO2max réellement enregistré avec sa date, précision GPS) ;
  VO2max = mesure Santé uniquement (jamais une estimation) ; météo = observation
  enregistrée OU archive Open-Meteo identifiée comme telle (jamais l'actuelle) ;
  toute donnée indisponible signalée ; provenance affichée par section.
- Autonomie : cache des 20 séances enrichi (enrichissements + analyses,
  rétrocompatible v1), détail consultable hors ligne, enrichissement iPhone via
  WatchConnectivity quand disponible sans l'exiger, chargement progressif,
  historique non ralenti, séances non synchronisées préservées.
- Livrables : `project-management/deployment/corrective-03/` (CORRECTIONS,
  VALIDATION, RECETTE-SERIES-7, captures) ; recette physique utilisateur sur les
  5 cas (iWorkout, app Exercice d'Apple, autre app, données partielles, sans
  iPhone/réseau) ; périmètre C02 gelé non modifié.

## v1.1 — Prochaine version fonctionnelle (après validation de v1.0.1)

- P1 : refonte graphique générale de l'app watch (réservée à IW-06).
- P1 : compte développeur payant → profils plateforme watchOS (installation standard
  depuis l'app Watch) + WeatherKit (météo live) + livraison HealthKit en arrière-plan.
- P2 : export GPX/CSV depuis la montre, comparaisons de séances sur watch.

## Règles de versionnage

- Toute exigence ajoutée post-validation d'une version passe dans la version suivante.
- Une correction bloquante (P0) détectée sur une version livrée ouvre un corrective
  (IW-01-Cxx) sur la même version, avec sa propre checklist et son archive.
