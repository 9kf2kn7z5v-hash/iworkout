# Mandat IW-01-C03 — Enrichissement du détail de séance Apple Watch

## Objectif

Transformer l'actuel détail de séance trop sommaire en une fiche
complète et ergonomique, pour toutes les courses, quelle que soit
l'application d'origine.

Sauvegarder et commiter préalablement C01 sur une révision
identifiée, sans prétendre que sa recette physique est terminée.

## 1. Interface

Utiliser une ScrollView verticale avec des sections distinctes.

- En-tête : date, source de la séance, distance en grand.
- Résumé : durée active, allure moyenne et calories.
- Allure : moyenne, meilleur km, vitesses moyenne et maximale.
- Cardio : FC min/max/moyenne, graphique FC et zones colorées.
- Performance : splits kilométriques et VO2max.
- Biomécanique : cadence, longueur de pas, puissance.
- Altimétrie : dénivelés et altitudes.
- Météo : température, ressenti, humidité, vent, rafales,
  direction et précipitations selon disponibilité.
- Parcours : carte et tracé.

Utiliser des composants SwiftUI réutilisables, des icônes
SF Symbols, des cartes compactes, des chiffres monospacés,
une grille de deux colonnes lorsque adaptée et des graphiques
Swift Charts simplifiés.

Respecter les dimensions des Series 7 de 41 et 45 mm.
Aucun texte tronqué ni chevauchement.

## 2. Données

- Même écran pour les séances iWorkout et les séances importées.
- Exploiter les statistiques, échantillons et métadonnées HealthKit.
- Réutiliser les calculateurs et formateurs du framework partagé.
- Ne pas dupliquer la logique de calcul de l'iPhone.
- VO2max : uniquement une valeur effectivement enregistrée dans
  HealthKit, avec sa date de mesure. Aucune estimation iWorkout.
- Météo : observations enregistrées ou données historiques
  identifiées comme telles, jamais la météo actuelle à la place.
- Toute donnée indisponible doit être signalée.
- Distinguer les mesures, calculs et estimations documentées.

## 3. Autonomie et performances

- Enrichir le cache persistant des 20 séances récentes.
- Permettre la consultation des détails hors ligne.
- Enrichir les séances via l'iPhone lorsqu'il est disponible,
  sans rendre celui-ci obligatoire.
- Chargement progressif et mise en cache des analyses.
- Ne pas ralentir l'ouverture de l'historique.
- Préserver toutes les séances non synchronisées.

## 4. Validation

Tester les séances :
- Enregistrées avec iWorkout.
- Enregistrées avec l'application Exercice d'Apple.
- Importées depuis une autre application.
- Avec des données partielles.
- Consultées sans iPhone ni réseau.

Exécuter tous les tests existants et ajouter les tests nécessaires.

Rapports et captures dans :
project-management/deployment/corrective-03/

Archive : iWorkout-IW-01-C03-review.zip

Ne pas modifier les corrections de signature de C02.
Ne pas commencer une autre mission.
