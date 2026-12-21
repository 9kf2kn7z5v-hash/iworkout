# IW-RELIABILITY-01 — audit et correctifs

Base GitHub : `22026059a2f985ebfad7b8c744df639673490a1c` (main).
Branche de travail : `fix/iw-reliability-01`.
Date : 21 décembre 2026.

## Correctifs apportés

| Domaine | Défaut constaté | Correction |
| --- | --- | --- |
| Persistance (P0) | Accusé Watch envoyé même si l'écriture iPhone échouait ; snapshot supprimé même si finalisation échouait | Accusé positif seulement après sauvegarde ; conservation et récupération de la séance en cas d'échec |
| Persistance (P0) | Snapshot dans le répertoire des séances : risque d'inclusion dans l'historique et le manifeste | Seuls les fichiers UUID.json correspondant au contenu sont considérés comme des séances persistées |
| Stockage | Remplacement fichier fragile lors de la première création | Écriture atomique directe dans les stores |
| Synchronisation | Fragments invalides, total incohérent, identifiant encodé différent de celui de l'enveloppe | Validation du fragment et de l'identité avant acceptation du résultat |
| Allure live | Plateaux ignorés, allure périmée conservée ; intervalle à travers une pause | Accepter les plateaux, expirer l'allure, réinitialiser les ancrages à la reprise |
| Temps et splits | Pauses hors période, invalides ou chevauchantes ; temps compté deux fois | Union des pauses, rognage, correction des blocs actifs |
| Zones FC | Durée mal attribuée si échantillons non triés ou pauses | Tri, bornes temporelles et exclusion des pauses |
| Dérive et TRIMP | Couverture inférée par le nombre de données ; pauses comptées dans la vitesse et la charge | Couverture temporelle observée, pondération de la FC et de la puissance, durée active exacte |
| Cadence / compteurs | Interprétation absolue possible malgré un total par incréments ; timestamp au début au lieu de fin | Série cumulative placée en fin d'intervalle ; choix de l'interprétation fondé sur la cohérence du total pour les anciens appels |
| HealthKit | Requêtes sur plage temporelle pouvaient mélanger d'autres sources ; lecture brute dangereuse | Prédicat par séance, conversions compatibles, pas de valeur substituée si association absente |
| Santé importée | Date de fin fabriquée depuis durée active, date VO2max fabriquée, résumés persistés comme détails complets | Fin réelle, pauses réelles, date de mesure VO2max réelle et sélection proche de la fin ; import seulement après lecture détaillée réussie |
| Météo/dénivelé | Valeurs HKQuantity ignorées ; cap associé à la date de téléchargement | Conversion unitée, valeurs d'archive au temps d'observation |
| Graphiques / affichage | Crash possible lors de conversion Double non finie → Int ; décimation dépassant sa limite | Gardes de conversion et décimation bornée conservant les extrémités |
| Activités | Page sans nouvelle entrée arrêtait toute pagination ; doublons/horodatages identiques ; erreur assimilée à fin | Curseur strict, traitement des ex æquo, poursuite des pages filtrées, nouvelle tentative explicite |
| Watch historique | Recherche plafonnée (autres sports peuvent masquer des courses) ; erreur écrasant le cache | Profondeur adaptative, conservation du cache et des séances locales |
| Analyses | Cache de formule ancienne accepté, notamment sur Watch | Version 6 et empreinte de la source ; cache Watch invalidé si obsolète |
| GPS | Coordonnées non valides acceptées dans certains cas | Validation du domaine latitude/longitude |

## Vérifications réellement effectuées

- Relecture du code source récupéré depuis le commit de référence, des tests associés, de la roadmap et de l'état de mission.
- Vérification documentaire Apple : métadonnées [température](https://developer.apple.com/documentation/healthkit/hkmetadatakeyweathertemperature), [humidité](https://developer.apple.com/documentation/healthkit/hkmetadatakeyweatherhumidity), [dénivelé](https://developer.apple.com/documentation/healthkit/hkmetadatakeyelevationascended), [échantillons associés](https://developer.apple.com/documentation/healthkit/adding-samples-to-a-workout), [quantités condensées](https://developer.apple.com/documentation/healthkit/hkquantitysample/quantity).
- `git diff --check` et syntaxe Bash de `scripts/compile-check.sh` : PASS dans l'environnement de travail.
- Cas de régression ajoutés aux suites existantes (pas de régénération du projet Xcode).
- Manifeste SwiftPM hôte et workflow macOS : permettent de vérifier les tests et de compiler le code iOS/watchOS sans signature.
- Aucun SDK Apple ni compilateur Swift n'est disponible dans l'environnement Linux de cette intervention. **Les tests Swift et les builds ne sont pas déclarés réussis.**

## Garde de validation avant fusion

1. Vérifier la suite de tests Swift via `swift test` ou `scripts/run-host-tests.sh` sur macOS.
2. Compiler les cibles iOS et watchOS en Swift 6 strict : `bash scripts/compile-check.sh`.
3. Exécuter les UI tests existants et contrôler les vues activité, détail, carte, graphiques et sommeil sur les deux apparences.
4. Recette avec jeu réel HealthKit : activité avec pause, données condensées, VO2max absent ou présent, météo typée, activités aux mêmes dates, plus de 60 activités non-course sur Watch.
5. Recette physique Watch autonome sans iPhone/réseau, pause/reprise, sauvegarde, synchronisation en différé. Simuler un échec de persistance et contrôler l'absence d'ACK positif.
6. Confirmer l'installation et la signature sur l'appareil réel ; aucun changement de signature/provisioning dans ce lot.

## Limites / suite de l'audit

- Les algorithmes non repris directement dans ce lot (en particulier filtrage et interpolation GPS détaillés, meilleur temps sur distance standard, validation du sommeil sur données réelles, charge aiguë/chronique et répartition d'altitude) nécessitent encore un audit par jeux de référence. L'objectif « tous les algorithmes / tous les bugs » n'est **pas** déclaré atteint.
- Les séries HealthKit condensées restent interprétées à partir des intervalles ; l'accès aux quantités individuelles est une étape possible après validation sur appareil. Les anciennes séries persistées ne sont pas écrasées automatiquement sans preuve de provenance.
- La lecture de 30 activités côté liste et la consolidation des activités déjà enregistrées localement restent distinctes ; vérifier le comportement global des statistiques sur plusieurs années (les statistiques ne doivent pas dépendre du scroll).
- Le modèle v3 est rétrocompatible pour les champs optionnels. Les séances importées historiques seront enrichies par le backfill ; la date VO2max ancienne ne peut être réparée que si Santé fournit une mesure réelle.
- Ne pas attribuer une formule ou zone cardiaque personnalisée à Apple sans validation documentaire et décision explicite ; les réglages existants sont conservés.
- Le dépôt était public lors de l'audit. Le .gitignore limite l'ajout futur de fichiers locaux ; il n'efface aucun fichier déjà versionné ni l'historique. Faire une revue de confidentialité des journaux, archives, captures et données personnelles avant de conserver ce dépôt public.


## Complément — sommeil et récupération

- Normalisation des intervalles HealthKit : aucune double comptabilisation, stade détaillé prioritaire sur le sommeil générique ; conflit entre stades de sommeil ramené au sommeil non spécifié, conflit veille/sommeil indéterminé (pas inventé). Le temps au lit et les trous ne comptent pas dans le sommeil mesuré. [Documentation Apple](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis).
- La nuit précédente est calculable indépendamment de la suivante ; sélection de la dernière nuit significative terminée avant la séance. La baseline ne comprend pas une nuit encore en cours.
- Correction du décodage de l’écart HRV (qui lisait auparavant l’écart FC). L’hypnogramme distingue les stades génériques de l’éveil. Formule sommeil v2 et analyse v6.
- Quatre cas de régression supplémentaires, non exécutés dans cet environnement. Vérifier la priorité des sources sur un jeu de données HealthKit réel ; la règle de résolution n'est pas celle de l'application Santé.

## Deuxième lot — records, GPS, statistiques et pagination

- Records standards : recherche de la meilleure fenêtre contiguë de distance sur la série cumulative interpolée, et non uniquement depuis le départ. Temps écoulé, pauses intérieures comprises ; temps des splits distinct (actif). Pas d'extrapolation au-delà de la série disponible. Les records restent des estimations, non homologuées ; les longs trous de mesure nécessitent une validation supplémentaire.
- Splits : kilomètre terminal exact classé complet ; bornes et valeurs non finies contrôlées ; fraction non mesurée non inventée.
- GPS : tri chronologique, doublons temporels et coordonnées invalides écartés, gestion du franchissement de l'antiméridien ; agrégation des routes Santé multiples. Altitude sous le niveau marin admise ; précision verticale négative traitée comme indisponible. Dénivelé calculé sur segments valides, métadonnées Santé valides prioritaires. Répartition exacte des variations d'altitude aux frontières des splits encore à vérifier.
- Statistiques : catalogue de résumés des courses Santé indépendant de la pagination, fusion avec les séances locales, information de lecture partielle, agrégats de distance et durée et fenêtres temporelles cohérentes. Les records détaillés ne couvrent que les séances disposant de séries ; la charge TRIMP n'est pas inventée quand les données cardiaques manquent. Les résumés ne sont pas persistés comme des analyses détaillées. Aucun indicateur de charge ne constitue un diagnostic.
- Activités : plafond d'affichage initial de 30, extension par 30 au défilement, fusion ordonnée dans la plage Santé déjà lue.
- Analyse v7, formule des records v2, dénivelé v3 et invalidation des anciens caches.
- Vérification indépendante du modèle mathématique des records : 1 000 séries monotones générées (incluant des plateaux), comparaison des candidats optimaux à un balayage exhaustif sur la grille entière en Python ; résultat concordant. Ce contrôle n'exécute pas le code Swift.
- La CI initiale n'a pas démarré les jobs (annulés avant compilation) ; migration vers le runner macos-26 et correction du script de compilation. La compilation Swift 6, les tests Swift et les recettes iOS/watchOS réelles restent à confirmer avant fusion.

## Troisième lot — cohérence des splits et du dénivelé

- Un seul filtre altimétrique global calcule les variations GPS retenues (seuil historique de 2 m). Pour chaque split, la variation est répartie proportionnellement au recouvrement temporel de l'intervalle entre références. Les fenêtres adjacentes n'entraînent ni perte ni double comptage du dénivelé GPS estimé. Le total HealthKit déclaré conserve sa priorité, et peut naturellement différer de l'estimation GPS par split.
- Un trou GPS supérieur à 60 secondes rompt la référence altimétrique (seuil empirique, choisi pour éviter de créer une pente fictive). Aucun dénivelé n'est reconstitué à travers ces trous. Cette règle ne garantit pas la précision verticale de l'appareil.
- Les moyennes/min/max des splits ne retiennent plus les échantillons non finis, négatifs ou pendant les pauses ; couverture estimée avec la durée effectivement observée. Le compteur de pas est trié et borné aux instants mesurés (aucune extrapolation des pas hors série).
- Versions de formule : dénivelé v4, splits v3, analyse v8. Trois tests supplémentaires (frontière, trou GPS, valeurs invalides/pauses), assertion de version existante mise à jour. Tests Swift et compilation non exécutés localement.

## Quatrième lot — acquisition Watch et cycle de vie

- Acquisition indépendante des compteurs de distance/pas et de la longueur de pas : les lots HealthKit peuvent arriver séparément. Cadence issue du compteur de pas si récent, sinon repli par distance et longueur de pas récente. Fenêtre de fraîcheur 20 s, intervalle maximal 30 s, rejet des pics au-delà de 300 pas/min : seuils empiriques à vérifier sur appareil, pas des limites physiologiques universelles.
- Collecte explicite des types de biomécanique disponibles (vitesse, puissance, longueur de pas, temps de contact au sol, oscillation verticale, compteur de pas). Dates des mesures instantanées conservées quand Santé les fournit ; données initiales mises en tampon pendant le démarrage. Aucun ancien échantillon de cadence/puissance/cardio présenté indéfiniment comme courant.
- Compteur de pas HealthKit stocké séparément des estimations, provenance optionnelle rétrocompatible. Pas réels prioritaires dans l'analyse ; enrichissement par les échantillons associés lorsqu'ils existent. Aucune somme extrapolée sur de longues lacunes de cadence ; estimation par intégration seulement si au moins 80 % du temps actif est couvert.
- Cycle de vie : démarrage à la date HealthKit, événements système de pause/reprise et d'arrêt suivis, attente d'arrêt sans perdre un callback rapide, arrêt possible pendant la reprise. La sauvegarde reste visible pendant la finalisation. Fermeture du temps actif et des pauses lors d'un échec ; snapshot mis à jour en pause et avant finalisation. Les données de la séance précédente sont écartées des callbacks.
- Agrégats : valeurs finies dans la séance (hors pauses), extrema cardio chronologiques, conservation des agrégats valides en l'absence de séries récupérées, conversions HealthKit sûres. Dénivelé live rompu après un trou GPS de 60 s comme le calcul post-séance.
- Documentation Apple consultée : [lots de données](https://developer.apple.com/documentation/healthkit/hkliveworkoutbuilderdelegate/workoutbuilder(_:didcollectdataof:)), [collecte des types](https://developer.apple.com/documentation/healthkit/hkliveworkoutdatasource), [statistiques](https://developer.apple.com/documentation/healthkit/hkstatistics), [finalisation](https://developer.apple.com/documentation/healthkit/hkworkoutbuilder).
- Analyse v9, foulée v3. Neuf tests de régression de plus (cadence désynchronisée, priorité/expiration/réinitialisation, agrégats, transitions, pas mesurés et couverture, sérialisation). Vérifications statiques locales uniquement ; aucune exécution Swift ni recette HealthKit réelle dans l'environnement Linux.
