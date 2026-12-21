# Mandat IW-UI-01-C01 — Finitions ergonomiques et graphiques

Conserver la charte IWTheme et les composants existants.

## 1. Corrections P0

- Diagnostiquer l'incohérence entre l'allure moyenne du résumé
  (5'32"/km) et celle du graphique (1163 s/km).
- Déterminer si la cause vient des fixtures, des données
  ou du calcul.
- Corriger le graphique d'allure : afficher min:s/km
  sur les axes, les statistiques et le curseur.
- Respecter les unités métriques/impériales.
- Corriger « Aucune séance sur cette période » alors que
  la synthèse contient des séances et des kilomètres.

## 2. Accueil

Dans la carte Dernière course :
- Grille équilibrée 2 × 2 :
  distance | durée
  allure | fréquence cardiaque
- Réduire les cartes imbriquées superflues.
- Harmoniser les espacements et les alignements.

## 3. Activités

Revoir la composition des cartes :
- Miniature du parcours à gauche.
- Distance en caractères de 22 pt semibold.
- Date et nom de séance en texte secondaire.
- Durée, allure moyenne et FC moyenne parfaitement lisibles.
- Source de l'activité discrète.
- Aucun texte tronqué.

## 4. Détail de séance

- Regrouper distance, durée, allure et FC moyenne dans
  un résumé principal visible dès l'ouverture.
- Placer la carte immédiatement après ce résumé.
- Masquer la tab bar sur le détail pour exploiter
  davantage la hauteur de l'écran.
- Conserver la navigation retour native.
- Ajouter une navigation rapide vers les sections :
  Performance / Cardio / Parcours / Météo / Récupération.
- Ne supprimer aucune métrique existante.

## 5. Graphiques

- Utiliser des axes et unités adaptés à chaque métrique.
- Rendre les variations suffisamment lisibles sans
  déformer les données.
- Harmoniser les statistiques min/moy/max.
- Vérifier le curseur synchronisé.
- Calculer les statistiques sur les données sources,
  avant décimation graphique.

## 6. Statistiques

Ordre imposé :
1. Sélecteur de période.
2. Synthèse distance/durée/nombre de courses.
3. Graphiques de progression.
4. Records.
5. Charge d'entraînement.
6. Indicateurs physiologiques, dont VO2max.

Ne pas placer une grande carte VO2max indisponible
en première position.

## 7. Sécurisation du mode démonstration

Isoler strictement les fixtures et le live synthétique
des builds de production et des données réelles.

## 8. Validation

- Conserver les 259 tests existants.
- Ajouter des tests des incohérences corrigées.
- Tester les tailles de texte agrandies.
- Capturer toutes les sections, y compris météo,
  récupération, comparaison et détails Santé importés.
- Modes clair et sombre.

Livrables :
project-management/ui/IW-UI-01-C01/
iWorkout-IW-UI-01-C01-review.zip

Ne pas modifier la configuration de signature.
Ne pas commencer la refonte Watch.
