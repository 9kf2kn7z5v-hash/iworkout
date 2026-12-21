# Mandat IW-UI-01-C02 — Refonte du détail de séance et exhaustivité HealthKit

Effectuer un commit de référence avant modification.
Ne pas travailler en parallèle de C01.
Ne pas modifier le provisioning.

## 1. Réduire la taille générale de l'interface

L'interface actuelle est trop grossière et manque de densité informative.

Modifier IWTheme :

- Valeurs principales : 30 à 32 pt au lieu de 40 pt.
- Valeurs secondaires : 19 à 22 pt.
- Titres de section : 16 à 17 pt semibold.
- Libellés : 12 à 13 pt.
- Padding des cartes : 12 pt.
- Espacement entre sections : 14 pt.
- Espacement entre éléments : 8 pt.
- Arrondis des cartes : 12 pt.
- Marges horizontales : 14 pt.

Conserver Dynamic Type et les zones tactiles de 44 pt.
Appliquer cette densité à toute l'application iPhone.

## 2. Organisation du détail de séance

Créer une carte indépendante pour chaque famille de données :

1. Résumé de séance.
2. Parcours.
3. Allure et vitesse.
4. Fréquence cardiaque.
5. Zones cardiaques.
6. Performance et splits.
7. Cadence.
8. Puissance.
9. Biomécanique.
10. Altimétrie.
11. VO2max.
12. Météorologie.
13. Sommeil précédent.
14. Sommeil suivant et récupération.
15. Qualité des données.

Chaque carte contient, selon la pertinence :
- Un titre et une icône sémantique.
- Les indicateurs principaux.
- Un graphique.
- Les valeurs min/max/moyenne.
- La provenance des données.

Éviter les petites cartes imbriquées dans chaque grande carte.
Utiliser des colonnes de métriques sans fond individuel.

## 3. Audit HealthKit — P0

Prendre comme cas de référence la course réelle de 13 km
signalée par l'utilisateur.

Pour chaque métrique manquante, identifier exactement :
- Le type HealthKit interrogé.
- L'autorisation demandée.
- La requête exécutée.
- Le nombre d'échantillons récupérés.
- La couverture temporelle.
- Les conversions d'unités.
- Les données conservées après import.
- Les conditions provoquant leur absence à l'écran.

Vérifier notamment :
- HKWorkout.statistics(for:).
- HKWorkout.metadata.
- HKQuery.predicateForObjects(from:).
- HKQuantitySeriesSampleQuery.
- HKWorkoutRouteQuery.

Gérer les échantillons HealthKit condensés et agrégés.

Comparer les résultats avec les données accessibles
dans l'application Santé et Exercice d'Apple.

Ne pas confondre une donnée non récupérée avec
une donnée réellement indisponible.

Corriger également l'import des anciennes séances.
Recalculer leurs analyses sans créer de doublons.

## 4. Altimétrie

Ordre de priorité :

1. Métadonnées HealthKit :
   - HKMetadataKeyElevationAscended.
   - HKMetadataKeyElevationDescended.
2. Autres données altimétriques associées à la séance.
3. Calcul documenté depuis les altitudes du tracé GPS.

Ne jamais remplacer un dénivelé HealthKit disponible
par une estimation GPS moins fiable.

Carte Altimétrie :
- Dénivelé positif.
- Dénivelé négatif.
- Altitude min/max.
- Profil altimétrique Swift Charts.
- Axe horizontal en temps ou distance.
- Surface sous la courbe.

## 5. Allure, cadence, puissance et biomécanique

Récupérer réellement les types HealthKit disponibles :

- runningSpeed.
- runningPower.
- runningStrideLength.
- runningGroundContactTime.
- runningVerticalOscillation.
- stepCount.
- distanceWalkingRunning.

Pour la cadence :
- Exploiter les pas associés à la séance et la durée active
  lorsque les données le permettent.
- Sinon, calcul documenté depuis la vitesse et la longueur de pas.
- Ne pas présenter une valeur dérivée comme une mesure directe.

Créer des cartes distinctes :

Cadence :
- Min/max/moyenne.
- Graphique en pas/minute.

Puissance :
- Min/max/moyenne en watts.
- Graphique.

Biomécanique :
- Longueur de pas.
- Nombre de pas.
- Oscillation verticale.
- Temps de contact au sol.
- Graphiques et statistiques lorsque disponibles.

## 6. Performance et splits

Diagnostiquer pourquoi une course de 13 km ne fournit
pas les splits attendus.

Utiliser en priorité la série de distance HealthKit.
Gérer les échantillons condensés.

En l'absence de série exploitable, utiliser le tracé GPS
avec une provenance explicitement dérivée.

Afficher :
- Splits kilométriques.
- Fraction finale.
- Allure, FC, cadence, puissance et dénivelé par split
  lorsque disponibles.
- Meilleur et moins bon kilomètre.
- Temps standards.

Respecter les pauses et la durée active.

## 7. Zones cardiaques

Remplacer la représentation actuelle par un histogramme
horizontal à cinq lignes.

Exemple de composition :

Z5 · Maximal       ███             03:24   8 %
Z4 · Seuil         ███████         09:12  21 %
Z3 · Aérobie       ████████████    18:40  43 %
Z2 · Endurance     ██████          10:28  24 %
Z1 · Récupération  █               01:44   4 %

Pour chaque zone :
- Nom et bornes en bpm.
- Barre horizontale proportionnelle.
- Couleur de la charte.
- Temps passé.
- Pourcentage.

Toutes les barres doivent utiliser la même échelle.
Afficher distinctement les intervalles non classifiables
si la couverture cardiaque est incomplète.

## 8. Météorologie

Ordre de priorité par donnée :

1. Observations réellement enregistrées par iWorkout.
2. Métadonnées météo du HKWorkout :
   température, humidité et conditions notamment.
3. API gratuite Open-Meteo pour les données manquantes.

Utiliser les données historiques correspondant à la date
et à la position de la séance.

API officielle :
https://open-meteo.com/en/docs/historical-weather-api

Gérer également les séances récentes lorsque l'archive
historique n'est pas encore disponible.

Carte Météo :
- Icône représentant les conditions météo.
- Température.
- Ressenti.
- Humidité.
- Vitesse du vent.
- Rafales.
- Direction du vent.
- Pression.
- Précipitations.

Persister les résultats et leur provenance.
Ne pas effectuer une nouvelle requête à chaque ouverture.
Aucun zéro fictif.
Ne jamais utiliser la météo actuelle pour une ancienne course.

## 9. Sommeil — refonte complète

Créer deux cartes :
- Nuit précédant la séance.
- Nuit suivant la séance.

Dans chacune :

A. Synthèse
- Date de la nuit.
- Heure d'endormissement et de réveil.
- Durée totale du sommeil.

B. Hypnogramme
- Swift Charts avec RectangleMark.
- Axe horizontal = heures de la nuit.
- Quatre rangées :
  éveil, paradoxal, lent, profond.
- Segments colorés correspondant aux véritables intervalles.
- Légende et sélection interactive.
- Identité visuelle iWorkout.

C. Répartition
- Temps et pourcentage de chaque stade.
- Nombre et durée des réveils.

D. Mesures nocturnes
- FC.
- HRV.
- Fréquence respiratoire.
- SpO2.
- Température du poignet si disponible.
- Autres mesures HealthKit pertinentes.

Pour chaque mesure disponible :
- Graphique.
- Minimum.
- Maximum.
- Moyenne.

Ne plus présenter le sommeil comme une liste brute de chiffres.
Ne pas inventer les stades ou remplir artificiellement
les intervalles sans données.
Gérer les chevauchements entre sources HealthKit.

## 10. Carte du parcours — BUG P0

Le tracé disparaît lorsque l'utilisateur sélectionne
« Allure » ou « FC » et ne revient pas en mode Uni.

Corriger impérativement ce comportement.

- Conserver une géométrie GPS immuable.
- Dessiner systématiquement le tracé de base.
- Superposer la coloration par allure ou FC uniquement
  sur les segments disposant de données exploitables.
- Conserver le tracé neutre sur les segments non mesurés.
- Associer les mesures aux positions par horodatage.
- Gérer les collections vides et les valeurs constantes.
- Ne pas modifier le parcours source lors du changement de mode.
- Conserver la caméra et le niveau de zoom.
- Restaurer immédiatement le mode Uni.
- Afficher une légende de couleur avec les unités.

Tester plusieurs fois :
Uni → Allure → FC → Uni.

Le tracé ne doit jamais disparaître si les coordonnées
GPS sont disponibles.

## 11. Validation

Tester impérativement :
- La véritable course de 13 km.
- Une ancienne séance Exercice d'Apple.
- Une séance iWorkout.
- Une séance aux données partielles.

Produire une matrice des métriques :
HealthKit disponible | récupérée | persistée | affichée.

Exécuter tous les tests existants et ajouter
les tests de non-régression nécessaires.

Fournir des captures de CHAQUE carte en modes
clair et sombre.

Rapports :
project-management/ui/IW-UI-01-C02/

Archive :
iWorkout-IW-UI-01-C02-review.zip

Ne commencer aucune autre mission.
