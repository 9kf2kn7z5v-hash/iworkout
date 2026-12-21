# Mandat IW-01-C01 — Corrections bloquantes (original, intégral)

Retour utilisateur sur appareils physiques :

- Installation depuis l'application Watch bloquée à 99 %.
- Crash systématique au démarrage d'un exercice.
- Historique des activités absent.

La mission IW-01 n'est pas validée.

## 1. Crash Apple Watch — P0

- Récupérer et symboliquer le rapport de crash réel.
- Identifier précisément la ligne et la cause racine.
- Vérifier notamment :
  - Les conversions d'unités HealthKit (.count() vs count/min
    pour la fréquence cardiaque).
  - Les autorisations HealthKit et CoreLocation.
  - HKWorkoutSession et HKLiveWorkoutBuilder.
  - WorkoutEngine et ses transitions d'état.
  - L'initialisation des services de météo et de localisation.
- Vérifier que l'indisponibilité de WeatherKit ne peut jamais
  empêcher l'enregistrement d'une séance.
- Corriger la cause racine et ajouter des tests de régression.

Ne pas masquer les exceptions ni désactiver les fonctionnalités
pour éviter le crash.

## 2. Installation Apple Watch — P0

- Diagnostiquer le blocage à 99 % avec les journaux système.
- Poursuivre la comparaison avec le projet RefWatch natif.
- Vérifier les profils de provisioning, les signatures,
  les entitlements et l'intégration du compagnon.
- Distinguer installation directe devicectl et installation
  depuis l'application Watch.

Ne pas déclarer l'installation standard résolue tant que
celle-ci reste bloquée.

## 3. Historique des activités — P0

Vérifier séparément l'iPhone et l'Apple Watch.

Contrôler l'intégralité du flux :
HealthKit → requête → import → persistance → affichage.

- Vérifier les autorisations et les types HealthKit demandés.
- Vérifier les prédicats, filtres, limites et périodes de recherche.
- Examiner HealthKitActivityReader, HealthWorkoutImporter,
  PhoneAppModel, SessionStore et HistoryListView.
- Vérifier l'import automatique au démarrage et l'import manuel.
- Vérifier l'actualisation de l'interface après import.
- Confirmer l'absence de doublons.
- iPhone : historique complet des courses HealthKit accessibles.
- Watch : vérifier la disponibilité et la règle des 20 séances
  récentes, sans modifier arbitrairement l'architecture de sync.

Attention : un résultat HealthKit vide ne prouve pas à lui seul
un refus d'autorisation de lecture.

## 4. Validation obligatoire

Sur appareils physiques :

- Démarrage d'une séance sans crash.
- Acquisition effective des métriques disponibles.
- Pause, reprise et arrêt.
- Enregistrement HealthKit.
- Persistance locale et synchronisation.
- Affichage des activités antérieures.

Exécuter également toute la suite de tests existante.

## 5. Livrables

project-management/deployment/corrective-01/

Archive : iWorkout-IW-01-C01-review.zip

Inclure les causes racines, corrections, tests, preuves,
captures et limitations restantes.

Ne supprimer aucune donnée utilisateur.
Ne commencer aucune autre mission.

## Complément IW-01-C01 — Captures utilisateur

- Installation compagnon bloquée alors qu'iWorkout est
  accessible sur la montre.
- Au redémarrage après crash, un bandeau de récupération
  de séance interrompue apparaît.

Investiguer également :

1. La cohérence entre le bundle installé directement et
   celui embarqué dans l'application iPhone.
2. Le contenu du snapshot persisté avant le crash.
3. La récupération et l'abandon d'une séance interrompue.
4. Le risque de boucle de crash lors de la récupération.
5. Les éventuelles pertes ou duplications de séances.

Corriger les défauts graphiques immédiats du bandeau :
- Aucun chevauchement.
- Aucun texte tronqué.
- Boutons correctement dimensionnés.
- Respect des zones de sécurité de l'écran Series 7.

La refonte graphique complète reste réservée à IW-06.

## Complément IW-01-C01 — Autonomie Apple Watch et corrections fonctionnelles (20/12)

### 1. Autonomie complète — P0

L'Apple Watch doit pouvoir enregistrer une course sans iPhone,
sans Wi-Fi et sans connexion cellulaire.

- Aucun prérequis WatchConnectivity pour démarrer une séance.
- Acquisition et calcul des métriques intégralement sur la montre.
- Persistance locale des réglages et des séances.
- Synchronisation différée au retour du téléphone.
- Ne jamais supprimer une séance locale non synchronisée.
- L'indisponibilité du réseau, de la météo ou du fond de carte
  ne doit jamais interrompre l'enregistrement.

### 2. Historique Apple Watch — P0

Afficher les 20 courses à pied les plus récentes, toutes
applications confondues, issues de HealthKit.

- Ne pas filtrer sur l'application source iWorkout.
- Fusionner les séances HealthKit et les séances locales.
- Dédoublonner par UUID HealthKit et identifiant de séance.
- Trier par date décroissante.
- Conserver un cache persistant consultable hors ligne.
- Actualiser au lancement, au retour au premier plan,
  après une séance et lors des synchronisations disponibles.
- Étudier HKObserverQuery pour les actualisations en arrière-plan
  autorisées par watchOS.
- Ne pas imposer l'ouverture de l'application iPhone.
- Afficher la date de dernière actualisation.

La limite de 20 concerne l'historique consultable, jamais
les séances en attente de transfert.

### 3. Écran de course en direct — P0

Actuellement, le démarrage affiche uniquement « Session en cours ».

Identifier et corriger le défaut de navigation ou de gestion
d'état empêchant l'affichage de LiveWorkoutView.

Dès confirmation du démarrage par HealthKit, afficher
automatiquement l'écran live en plein écran.

Organisation SwiftUI :

PAGE 1 — Course :
- Chronomètre actif en grands caractères.
- Distance cumulée.
- Allure actuelle lissée.
- Fréquence cardiaque colorée selon la zone.
- Allure moyenne.

PAGE 2 — Performance :
- Puissance.
- Cadence.
- Calories actives.
- Dénivelé disponible.

PAGE 3 — Navigation :
- Carte et tracé GPS.
- Boussole avec indicateur de fiabilité.
- Vent et météo, si disponibles.
- Tracé local sans fond cartographique en cas d'absence réseau.

PAGE 4 — Commandes :
- Pause / Reprise.
- Arrêter avec confirmation.

Utiliser TabView paginé, SF Symbols, chiffres monospacés,
contrastes élevés et zones tactiles confortables.

Toutes les valeurs doivent être alimentées par le moteur local.
Respecter les fréquences réelles d'acquisition des capteurs.
Afficher « — » lorsqu'une donnée est indisponible.

L'écran live doit réapparaître automatiquement à la réouverture
de l'application si une séance est toujours active.

### 4. Recette sur Apple Watch Series 7

Tester sur appareil physique avec l'iPhone éteint et les
connexions réseau de la montre désactivées :

- Consultation des 20 dernières courses disponibles.
- Démarrage d'une séance.
- Affichage et actualisation des métriques.
- Acquisition GPS.
- Enregistrement pendant la mise en veille de l'écran.
- Retour sur l'écran live.
- Pause, reprise et arrêt.
- Sauvegarde locale.
- Synchronisation après reconnexion.
- Absence de perte ou de duplication.

Ajouter ces exigences à la roadmap versionnée.

Ne pas commencer la refonte graphique générale.
Ne pas modifier les corrections de signature de C02.
