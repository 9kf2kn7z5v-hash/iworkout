# Audit puissance de course (IW-UI-01-C04 §7)

Périmètre : chaîne complète HealthKit → persistance → affichage de la
puissance de course (`runningPower`), et traitement des séances historiques
sans statistiques.

## 1. Autorisation

- La lecture `runningPower` fait partie du jeu de types en lecture demandé par
  l'application (ensemble HealthKit centralisé dans le module partagé).
- Refus d'autorisation : aucune série n'est lue ; la carte affiche
  l'indisponibilité explicite (jamais une valeur inventée).

## 2. Requête et lecture

- Lecture des échantillons de quantité sur la fenêtre de l'activité
  (début → fin), triés par date de début.
- Les échantillons **condensés** par HealthKit (intervalle de durée > 0,
  produit quand le volume est trop important) sont conservés comme intervalles
  puis aplatis : un échantillon ponctuel reste à sa date ; un échantillon qui
  démarre avant la fin de l'intervalle déjà retenu est écarté (double
  comptage).
- Unité : watt, convertie explicitement depuis l'unité stockée.

## 3. Persistance

- La série brute est persistée sur la séance (`powerSamples`).
- Les statistiques moyenne/max sont calculées **depuis la série réelle** au
  moment de l'import ; série vide → statistiques absentes (nil), jamais zéro.
- L'importateur v1 ne calculait pas ces statistiques : les séances importées
  avant C04 portent donc `avgPower`/`maxPower` vides alors que la série existe
  parfois.

## 4. Migration / backfill

- `importerVersion` porté à 2 : seules les séances importées avec une version
  antérieure sont relues.
- Au démarrage, chaque séance importée concernée est relue dans HealthKit par
  son identifiant d'activité (fenêtre de recherche autour de sa date de
  début) ; l'enrichissement applique :
  - les statistiques de puissance recalculées sur la série réelle ;
  - la cadence re-dérivée par fenêtres (voir AUDIT-CADENCE.md) ;
  - le dénivelé déclaré par la source (priorité absolue dans l'analyse) ;
  - l'humidité depuis les métadonnées officielles quand elle manque.
- Les champs déjà renseignés ne sont **jamais** écrasés.
- L'analyse est invalidée par le passage de version du schéma d'analyse
  (recalcul au premier accès) ; le rapport de récupération est conservé.

## 5. Affichage

- Carte « Puissance (W) » indépendante sur le système de graphiques commun :
  min/moyenne/max au-dessus de la courbe, courbe violette, axe global
  [Distance | Temps], valeur en W au point sélectionné, curseur synchronisé
  avec les autres graphiques de course.
- Série vide : message d'indisponibilité explicite (« Aucune puissance
  enregistrée pour cette séance (runningPower absent de la source). ») avec
  le nombre d'échantillons porté en provenance.

## 6. Limites connues

- L'Apple Watch seule ne mesure pas la puissance de course : celle-ci n'existe
  que si la source de l'activité l'a réellement enregistrée. Sur la grande
  majorité des courses Apple Watch, la carte doit donc afficher
  l'indisponibilité — c'est le comportement attendu, pas un défaut.
- Aucune estimation ni conversion depuis d'autres métriques n'est réalisée.

## 7. Vérifications

- Tests hôte : statistiques calculées sur la série réelle, séries vides →
  nil (suite importateur), idempotence du backfill par version.
- Suite UI simulateur : carte rendue, indisponibilité explicite sur les
  séances sans puissance.
- Appareil (course 13 km réelle) : à vérifier — attendu : absence de
  puissance signalée explicitement (pas de valeur inventée).
