# Records, projections et analyse de course

## Pourquoi un semi en 1 h 39 a pu coexister avec 1 h 43

Dans la révision précédant `c557d3e`, la carte de statistiques sélectionnait un meilleur temps toutes périodes confondues sur la distance immédiatement inférieure. Le calcul appliquait la formule de Riegel avec un exposant de 1,06. Il ignorait une performance à la distance cible dès lors qu’elle portait le marqueur d’interpolation. Or le calcul des records posait ce marqueur sur tous les temps. La révision suivante avait retiré la carte de projection.

Autre cause possible d’absence de record, le catalogue Santé contenait des résumés. Sans la série de distances, il ne pouvait pas isoler un semi au sein d’une sortie plus longue. Le libellé de la carte arrondissait par ailleurs le semi à « 21 km ». Ces défauts sont identifiables dans le code. Seul l’historique de l’appareil permettrait d’établir quelle activité a donné précisément 1 h 43.

Le nouveau calcul privilégie les performances récentes sur la distance elle-même. Le test `rollingHalf` reproduit un segment de 1 h 39 dans une sortie de 25 km. Le test `oldRecord` vérifie qu’un chrono de 1 h 39 ancien reste affiché quand des performances récentes conduisent à une projection plus lente. Les données de ces deux tests sont synthétiques.

## Mes records

Depuis **Statistiques**, ouvrir une distance ou une durée puis choisir **Top 10**, **Historique** ou **Par année**. Chaque résultat donne accès à son segment et à sa séance. Le journal permet de signaler une compétition. Le filtre extérieur ou intérieur utilise les métadonnées de Santé lorsqu’elles sont lues, les informations locales et le tracé GPS. Les activités sans classification restent dans la liste générale.

- Les 20 distances vont de 100 m à 100 km. Le mile vaut 1 609,344 m, le semi 21 097,5 m et le marathon 42 195 m.
- Les durées de 5, 10, 20, 30, 45, 60, 90 et 120 minutes maximisent la distance parcourue.
- Chaque séance apporte au plus un résultat par défi. Les copies locales produites par l’éditeur sont exclues. Une égalité conserve l’antériorité du record.
- Les chronos utilisent le **temps écoulé**. Une pause intérieure compte. Aux bornes d’un plateau, le premier passage peut terminer l’effort et le dernier peut le commencer.
- Les distances cumulées doivent être croissantes ou constantes. Les valeurs non finies et les régressions sont écartées. Le tracé GPS fournit un repli. La distance déclarée, si elle existe, plafonne les distances admissibles. Une série qui la dépasse de plus de 5 % ou un record dépassant 13 m/s est écarté par prudence. Ces seuils techniques ne remplacent pas un contrôle du capteur.
- Entre points, l’interpolation est linéaire. Les deux balayages testent les bornes de début et de fin de chaque intervalle. Leur coût est linéaire par objectif après normalisation. Une série de deux points ne décrit pas les efforts intermédiaires. Un temps global peut servir de borne haute si la distance a été atteinte et dépassée de 0,2 % au plus. Une durée entière correspondant exactement à un défi temporel est aussi utilisable.
- Les records de sprint sont sensibles à la fréquence des mesures. Une mesure à la minute rend les sprints individuels difficilement identifiables. Un résultat interpolé n’est jamais homologué.
- La carte filtre les points GPS par horodatage. FC moyenne pondérée par durée couverte, maximum observé et dénivelé calculé sur le segment utilisent uniquement les mesures disponibles. Les totaux de séance ne servent qu’à une séance entière.
- Le lecteur interroge séparément les séries de distance Santé. La consultation du détail charge le tracé et les données de santé complémentaires. Le cache des résultats Santé repose sur l’identifiant, les dates, la distance, le type d’effort et la version de formule. Il expire après 24 h et peut être renouvelé manuellement. Il se trouve dans Caches, avec protection complète des fichiers iOS. Il ne contient ni le tracé ni les séries brutes.

## Projections

Les distances proposées sont 5, 10, 15 km, semi et marathon. Les projections utilisent les 90 derniers jours pour le filtre sélectionné. Les paramètres temporels et les critères de confiance ci-dessous sont des choix de produit, sans validation clinique ou statistique.

| Affichage | Calcul et limite |
|---|---|
| Record | Meilleur temps écoulé connu à la distance cible, sans limite d’ancienneté. Les valeurs du résumé sont identifiées. |
| Niveau récent | Meilleure référence de la période sur la distance cible, sinon sur la distance standard immédiatement inférieure disponible, de 3 km au minimum et au quart de la cible au minimum. Les compétitions identifiées sont prioritaires à distance égale. |
| Projection indicative | Moyenne des trois meilleures références admissibles au plus. Le poids vaut 0,5 élevé à la puissance du nombre de jours écoulés divisé par 45. Aucune correction artificielle par le record historique. |
| Potentiel théorique | Plus petit temps équivalent parmi les distances admissibles récentes. Une sortie courte exceptionnellement rapide peut surestimer le potentiel sur une longue distance. |
| Objectif ambitieux | Scénario ajustable de 0,5 à 10 % de gain sur le niveau récent. La valeur initiale de 1 % constitue une hypothèse de travail. |
| Fourchette | Minimum et maximum des références équivalentes. Il faut au moins deux séances. La fourchette ne mesure pas la probabilité d’un chrono. |
| Confiance | Faible par défaut. Modérée dès deux références détaillées, écart maximal de 5 % et rapport des distances inférieur ou égal à deux. Élevée lorsque ces critères sont réunis avec trois compétitions sur la distance elle-même. |

L’extrapolation applique **temps × (distance cible / distance source)ᵏ**. L’exposant est de 1,06 par défaut. Avec trois distances distinctes en compétition couvrant au moins un facteur deux, une régression log–log estime un exposant personnel. Elle garde la plus longue distance standard par compétition puis le meilleur résultat par distance. Seuls les exposants entre 1 et 1,2 sont acceptés. Les sorties faciles, la météo, la fatigue, le dénivelé et la préparation spécifique ne sont pas corrigés.

Les équivalences [VDOT](https://new.vdoto2.com/calculator) et le [modèle de puissance de Riegel](https://www.sciencedirect.com/science/article/pii/S0765159724001618) supposent une préparation comparable. La projection utilise le second pour sa traçabilité et son ajustement possible à plusieurs distances individuelles. Le [travail de Vickers et Vertosick](https://doi.org/10.1186/s13102-016-0052-y) incite à la prudence sur le marathon. Les mesures de vitesse critique, propres aux efforts intenses plus courts, restent distinctes des prédictions de course longue.

## Ma progression

Depuis **Tendances**, choisir **Analyser ma progression**. Les données sont traitées localement et les calculs par séance sont réalisés hors de l’acteur principal. Les fenêtres couvrent des jours calendaires locaux, journée courante incluse. La vue Statistiques historique emploie, elle, des fenêtres glissantes de 7 ou 28 fois 24 heures.

| Mesure | Source, calcul et limite |
|---|---|
| Charge TRIMP et volume sur 7, 28, 42 et 90 jours | Total des distances et durées actives. La charge de Banister intègre chaque intervalle de FC en fonction de la réserve cardiaque, avec les paramètres des réglages. Les séances sans 30 intervalles valides ou sans couverture de 80 à 105 % du temps actif rendent la charge de leur fenêtre indisponible. Le volume reste visible. |
| Ratio, monotonie et contrainte | Rapport des moyennes journalières à 7 et 28 jours. La monotonie adapte le calcul de Foster aux TRIMP avec moyenne des 7 charges quotidiennes divisée par leur écart-type population. La contrainte multiplie la monotonie par la somme. L’écart-type nul rend les deux mesures indisponibles. Voir la [revue des méthodes de suivi de charge](https://www.mdpi.com/2076-3417/14/22/10465). |
| Charge aiguë, chronique et écart | Lissages journaliers du TRIMP initialisés à zéro sur 90 jours. Les poids valent 1 − exp(−1/7) et 1 − exp(−1/42). L’écart vaut charge chronique moins aiguë. L’historique incomplet peut fausser ces valeurs. Elles ne constituent ni un TSS, ni une prédiction de blessure, ni une mesure de fatigue. |
| Intensités | Pourcentages du temps de FC mesuré dans les zones configurées, hors pauses et trous supérieurs à 30 s. Seules les séries disponibles sont prises en compte. |
| Vitesse et puissance critiques | Maxima observés sur 3, 7 et 12 min, sans traverser les pauses. Régression linéaire de la distance en mètres ou du travail en joules sur le temps en secondes. Pente en m/s ou W et ordonnée à l’origine en m ou J pour D′ ou W′. Trois activités distinctes, taux décroissants, pente et réserve positives, R² d’au moins 0,98 et taux supérieurs à la pente sont requis. Les seuils de filtrage sont prudents, sans calibration individuelle. |
| Sommeil, VFC et corrélation | Plus long épisode de sommeil d’au moins trois heures par jour de réveil sur les 28 derniers jours. La dernière nuit est comparée à sept autres nuits au minimum. La VFC utilise la médiane des médianes quotidiennes SDNN sur 7 jours et sur la période antérieure, avec trois et sept jours mesurés au minimum. Pearson compare durée du sommeil et mètres par battement de la première course d’au moins 10 min suivant le réveil, sur huit jours distincts au minimum. Cette association n’est pas causale. |

Le [modèle de puissance critique](https://link.springer.com/article/10.1007/s40279-017-0688-0) et la [revue des mesures de vitesse critique en course](https://link.springer.com/article/10.1007/s40279-026-02410-x) reposent sur des efforts maximaux. Les maxima d’entraînement ne garantissent pas ce niveau d’engagement. D′ et W′ sont des paramètres du modèle. La puissance mesurée par différentes montres peut ne pas être comparable. Une interruption de plus de 65 s pour la distance ou de 30 s pour la puissance rompt la fenêtre. La recherche de distance est linéaire pour chaque durée, celle de puissance utilise une intégrale cumulée avec recherche dichotomique.

## Analyse de séance

Depuis les outils d’une activité, ouvrir **Analyse de performance**. Les données brutes restent inchangées.

| Mesure | Interprétation et prérequis |
|---|---|
| Allure à FC proche | Comparaison avec la médiane d’au moins trois courses antérieures sur 90 jours, à ±3 bpm et ±20 % de distance, pour une course d’au moins 1 km. Une différence de relief peut expliquer l’écart. |
| Gestion de l’effort | Temps actifs des deux moitiés de distance avec interpolation du franchissement. Le résultat diffère du chrono des records, calculé en temps écoulé. |
| Puissance et variabilité | Moyenne temporelle de puissance, écart-type temporel divisé par la moyenne en pourcentage. W/kg calculés avec le poids temporaire saisi sur la fiche. |
| Biomécanique | Comparaison du premier et dernier tiers du temps actif pour FC, vitesse, puissance, cadence, longueur de pas, oscillation et contact au sol. Au moins 3 minutes et 80 % de couverture dans chaque tiers. Le [ratio vertical](https://support.garmin.com/en-SG/?faq=BxJKzDA0bG4PpkPwwiK2d8) rapporte l’oscillation moyenne et la longueur de pas moyenne dans les mêmes unités, puis multiplie par 100. Il ne mesure pas directement l’économie métabolique. |
| Efficacité et réserve cardiaques | Mètres par battement estimés par distance divisée par le produit de la FC moyenne et des minutes actives. Réserve utilisée égale à (FC moyenne − repos) / (FC maximale − repos). Les valeurs de repos et maximale viennent des réglages. |
| Découplage | Sur au moins 20 minutes, comparaison des rapports vitesse/FC et puissance/FC entre moitiés du temps actif. Une baisse du rapport donne une valeur positive. Le capteur, le relief, les accélérations et la chaleur influencent le résultat. |
| Zones et récupération | Temps actif de première entrée et durée dans chaque zone. Différence entre dernière FC des 15 s finales et médiane des mesures à 1, 2 et 3 min, tolérance ±10 s. Un échantillon absent ne vaut jamais zéro. |
| Terrain | Segments GPS d’environ 100 m, sans pause ni trou de plus de 30 s, précision horizontale au plus 30 m. Montée ou descente au-delà de 2 % et de l’incertitude verticale, sinon plat. Les tronçons incomplets sont exclus. Vitesse ascensionnelle calculée sur le temps des montées. |

Les tests hôte `RunningRecordsTests`, `RacePredictionTests`, `SessionRecordsTests` et `PerformanceLabTests` couvrent les calculs avec des données synthétiques. Ils ne valident pas les autorisations Santé, la précision des capteurs ni la pertinence physiologique individuelle. Les scores de préparation, d’énergie, de seuil lactique, d’acclimatation, d’EPOC et les mesures gauche/droite ne sont pas déduits des données disponibles.

## Règles de calcul revues le 27 décembre 2026

| Donnée | Règle |
| --- | --- |
| Nuit après une séance | Première nuit qui suit, jamais la plus longue des nuits suivantes. Deux sommeils séparés de moins de 45 min forment une seule nuit. |
| Éveil de la nuit | Au moins la durée de la nuit moins le sommeil et le temps indéterminé, même si Santé n'a noté aucun réveil. |
| Dette et balance de sommeil | La dernière nuit compte si elle date de moins de 28 h. |
| VFC de référence | Dès 14 nuits mesurées, les mesures de jour ne servent plus à combler une nuit absente. |
| Stress | Comparé aux mesures prises à la même heure (± 3 h) quand il y en a 20 sur 7 jours, sinon à toute la période. |
| FC et cadence moyennes | Pondérées par le temps si les mesures couvrent 80 % de la durée active, sinon moyenne simple. Même règle pour chaque kilomètre. |
| FC moyenne d'une période | Pondérée par la durée des séances. |
| Pentes et terrain | Calculés sur des tranches lissées d'environ 60 m : le bruit d'altitude ne crée plus de fausses côtes. |
| Vitesse maximale (montre) | Mesurée sur cinq secondes au moins. |

## Mode de compilation

`deploy-devices.sh` installe désormais en Release. Sur simulateur, analyser les séances de `SessionDigestTests` prend 1,0 s au lieu de 4,0 s, et `SessionFiguresTests/longSession` 0,7 s au lieu de 3,2 s. Le défilement était déjà à 60 images/s dans les deux modes. Rien n'a été mesuré sur l'iPhone.
