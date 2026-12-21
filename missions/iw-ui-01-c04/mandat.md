# Mission IW-UI-01-C04 — Ergonomie et fiabilité du détail de séance

Prérequis : IW-STABILITY-01 terminée et crash résolu.
Intégrer les exigences restantes de C03.
Lire AGENTS.md, ROADMAP.md et la charte graphique.

Ne pas travailler sur plusieurs missions simultanément.
Ne pas modifier le provisioning ou l'installation Apple Watch.

## 1. Carte Résumé

Utiliser une grille compacte et alignée.

Placer impérativement côte à côte :
- FC moyenne / FC maximale.
- Puissance moyenne / Puissance maximale.

Conserver les autres métriques.
Utiliser des couleurs cohérentes par famille de données.
Valeurs numériques mises en évidence, libellés secondaires discrets.

## 2. Parcours — P0

La miniature de parcours doit être STATIQUE.

Utiliser MKMapSnapshotter pour générer le fond cartographique,
puis dessiner le parcours sur cette image.

Dimensions :
- Pleine largeur de la carte.
- Hauteur comprise entre 200 et 220 pt.
- Coins arrondis de 12 pt.
- Cadrage automatique du parcours complet.

Ajouter un Picker segmenté :
[ Uni | Allure | FC ]

Comportement :
- Uni : parcours monochrome.
- Allure : coloration selon l'allure mesurée.
- FC : coloration selon la fréquence cardiaque.
- Portions sans mesure : couleur neutre.
- Le tracé de base ne doit JAMAIS disparaître lors des changements.
- Départ et arrivée toujours visibles.
- Légende des couleurs et bornes réelles.

La miniature ne doit intercepter aucun geste de défilement,
de zoom ou de déplacement.

Un appui sur la miniature ouvre une carte interactive en plein écran
via fullScreenCover :
- Zoom.
- Déplacement.
- Recentrage sur le parcours.
- Sélecteur Uni / Allure / FC.
- Bouton de fermeture.
- Conservation du mode de coloration sélectionné.

Prévoir un rendu du tracé sans fond cartographique si nécessaire,
notamment hors connexion.

Tester 10 cycles Uni → Allure → FC → Uni sur appareil physique.

Documentation :
https://developer.apple.com/documentation/mapkit/mkmapsnapshotter

## 3. Système de graphiques commun

Créer un composant réutilisable IWMetricChart.

Utiliser Swift Charts :
- LineMark.
- RuleMark pour le curseur.
- PointMark pour la valeur sélectionnée.
- chartXSelection.

Tous les graphiques de course doivent proposer :
[ Distance | Temps ]

Distance sélectionnée par défaut.

Axe distance :
- Distance cumulée réelle en km.
- Départ à 0.
- Fin à la distance totale de la séance.
- Aucune association fictive temps/distance.

Axe temps :
- Temps écoulé depuis le début de la séance.
- Format mm:ss ou hh:mm:ss.
- Pas d'heure civile par défaut.

Interaction :
- Appui ou glissement sur la courbe.
- Affichage d'un curseur vertical.
- Affichage de l'abscisse et de la valeur f(x).
- Synchronisation de la sélection entre les graphiques.
- Interruption de la courbe lorsque les données sont absentes.

Présentation :
- Hauteur de 150 à 180 pt.
- Typographie compacte.
- Grille discrète.
- Minimum, moyenne et maximum au-dessus du graphique.
- Unités explicites.

## 4. Allure et vitesse

Une seule carte avec deux sélecteurs :

[ Allure | Vitesse ]
[ Distance | Temps ]

Allure sélectionnée par défaut.

Allure : min/km, axe vertical orienté pour afficher
les allures les plus rapides vers le haut.

Vitesse : km/h.

Les deux représentations doivent provenir des mêmes
données valides, avec conversion mathématique correcte.

## 5. Fréquence cardiaque

Carte indépendante :
- FC minimale.
- FC moyenne.
- FC maximale.
- Courbe rouge.
- Sélection Distance / Temps.
- Valeur en bpm au point sélectionné.
- Curseur synchronisé avec les autres métriques.

## 6. Zones cardiaques

Réorganiser entièrement cette carte.

Pour chaque zone, afficher dans cet ordre :

Z4 — Seuil
159–172 bpm
[████████░░░░░░░░░░] 42 %
                     28 min 14 s

Les valeurs ci-dessus sont uniquement illustratives.

Disposition :
- Première ligne : numéro et signification de la zone.
- Deuxième ligne : bornes FC min/max configurées.
- Troisième ligne : barre horizontale colorée et pourcentage.
- Quatrième ligne : durée exacte, alignée à droite.

Couleurs :
Z1 : gris
Z2 : bleu
Z3 : vert
Z4 : orange
Z5 : rouge

Afficher les cinq zones, y compris celles à 0 %.
Les pourcentages utilisent comme dénominateur le temps
effectivement classifiable.
Afficher séparément le temps sans mesure.

## 7. Puissance — P0

La puissance reste absente sur l'iPhone réel.

Auditer runningPower depuis HealthKit jusqu'à l'interface :
autorisation, requête, séries condensées, unités,
persistance, migration et affichage.

Afficher :
- Puissance minimale, moyenne et maximale en W.
- Courbe violette.
- Analyse par distance ou temps.
- Valeur au curseur.

Ne pas inventer de puissance lorsque HealthKit n'en fournit pas.

## 8. Cadence — P0

Auditer la cohérence du graphique actuel.

Vérifier notamment :
- Pas/minute.
- Durée réelle des intervalles.
- Pauses.
- Échantillons condensés.
- Doublons.
- Sources concurrentes.
- Distinction entre pas cumulés et incréments.
- Données manquantes.

Ne jamais produire de pics artificiels par division
sur des intervalles trop courts ou incorrects.

Comparer la cadence obtenue avec celle affichée
par Exercice d'Apple sur la même course.

## 9. Biomécanique

Dans la carte Longueur de pas, afficher deux courbes :
- Longueur de pas (m).
- Allure (min/km).

Utiliser deux axes Y clairement identifiés,
ou deux graphiques superposés visuellement alignés.
Les deux séries doivent partager le même axe X et le même curseur.

Afficher les deux valeurs au point sélectionné.

Ne pas fusionner directement les deux unités sur un axe unique.
Ne pas confondre corrélation visuelle et causalité.

Conserver les autres métriques biomécaniques :
oscillation verticale, contact au sol, etc.

## 10. Altimétrie — P0

Afficher impérativement, si les données existent :
- Dénivelé positif.
- Dénivelé négatif.
- Altitude minimale et maximale.
- Altitude de départ et d'arrivée.
- Profil altimétrique.
- Pentes.

Priorité aux métadonnées HealthKit :
HKMetadataKeyElevationAscended
HKMetadataKeyElevationDescended

Vérifier les données réelles de la course de 13 km.

Réimporter et enrichir les séances historiques si nécessaire.
Le recalcul des analyses seul ne suffit pas.

## 11. Performances — P0

Identifier pourquoi la carte reste vide.

Afficher les splits disponibles sous forme de tableau compact :

Km | Allure | FC | D+ | D− | Cadence | Puissance

Ajouter :
- Meilleur kilomètre.
- Kilomètre le plus lent.
- Dernier kilomètre partiel.
- Régularité.
- Meilleurs temps sur 400 m, 800 m, 1 km,
  1 mile, 3 km, 5 km, 10 km et distances standard
  supplémentaires lorsque la séance les permet.

Ne jamais dépasser la distance totale HealthKit.
Ne jamais extrapoler les portions non couvertes.

## 12. Météo

L'humidité manque toujours.

Récupérer prioritairement les métadonnées HealthKit,
notamment HKMetadataKeyWeatherHumidity.

Compléter les champs manquants individuellement via Open-Meteo,
même si une partie des données météorologiques existe déjà.

Afficher température, ressenti, humidité, vent, rafales,
direction, pression, précipitations et UV si disponibles.

Afficher les sources et dates des données.
Ne pas substituer la météo actuelle à une météo historique.

## 13. Filtres du détail de séance

Les badges actuels ne doivent plus être des ancres de navigation.

Créer un véritable sélecteur horizontal de filtres :

Tous | Performance | Cardio | Parcours | Biomécanique |
Altimétrie | Météo | Sommeil | Qualité

Comportement :
- Tous sélectionné par défaut.
- Un seul filtre actif à la fois.
- Appui sur un filtre : masquer toutes les cartes non concernées.
- Appui sur Tous : restaurer toutes les cartes.
- Nouvel appui sur le filtre actif : revenir à Tous.
- Repositionner le défilement au début du contenu filtré.
- Ne pas modifier le contenu ni l'ordre interne des cartes.

Style :
- Capsules compactes.
- Police 12–13 pt, Dynamic Type.
- Filtre actif : fond bleu, texte blanc.
- Filtre inactif : fond secondaire, texte principal.
- Barre de filtres accessible pendant le défilement.

## 14. Validation obligatoire

Les captures sur données fictives ne suffisent plus.

Sur l'iPhone physique :
- Tester la véritable course de 13 km.
- Comparer les métriques avec Santé/Exercice.
- Tester les trois modes du parcours.
- Ouvrir la carte en plein écran.
- Tester l'ensemble des filtres.
- Tester tous les curseurs graphiques.
- Vérifier l'hypnogramme sur des nuits renseignées.
- Vérifier les anciennes séances.
- Vérifier l'absence de crash.

Exécuter tous les tests existants.
Compiler iOS et watchOS en Swift 6 strict.

Produire les résultats dans :
project-management/ui/IW-UI-01-C04/

Archive : iWorkout-IW-UI-01-C04-review.zip
Rapports, captures et preuves de validation.
Aucun code source ni donnée Santé personnelle brute.

Ne pas déclarer la mission terminée si une anomalie
reste observable sur l'iPhone réel.
Ne démarrer aucune mission suivante sans autorisation.
