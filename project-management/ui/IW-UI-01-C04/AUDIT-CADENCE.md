# Audit cadence (IW-UI-01-C04 §8)

Périmètre : provenance des données de cadence, dérivation robuste par
fenêtres de 60 s (pas/minute réels), traitement des artefacts (intervalles
courts, pauses, condensés, doublons, sources concurrentes, cumulés vs
incréments, données manquantes) et comparaison avec l'app Exercice d'Apple.

## 1. Sources de données

- **Séances enregistrées par iWorkout** (montre) : le moteur de séance
  enregistre deux séries — une série de cadence brute (estimation du moteur,
  conservée) et un **compteur de pas cumulé** horodaté (valeur à chaque lot de
  mesures). Le compteur cumulé est la source canonique de la cadence affichée.
- **Séances importées** (app Santé / autre source) : aucun type « cadence »
  n'est lu ; seule la série `stepCount` est disponible. Elle est lue sous
  forme d'intervalles bruts puis **réconciliée** : si la dernière valeur brute
  approche le total déclaré par l'activité (±25 % ou 50 pas, le plus grand),
  la source stocke des valeurs déjà cumulées (conservées telles quelles) ;
  sinon les échantillons sont des incréments d'intervalle (somme progressive
  placée en fin d'intervalle).

## 2. Défaut de l'ancienne dérivation (avant C04)

La cadence était calculée par Δpas / Δt × 60 entre deux échantillons
consécutifs du compteur cumulé. Conséquences :

- quand la source **condense** la série en quelques valeurs espacées, tout un
  intervalle de pas est attribué au saut d'échantillon → **pic artificiel**
  (ex. 225 pas rapportés sur un écart de temps court → plusieurs centaines de
  spm sur un seul point) ;
- la division par un intervalle court ou irrégulier amplifie le bruit ;
- les pauses sans progression étaient écartées (comportement correct) mais la
  courbe restait faussée autour des trous.

## 3. Dérivation par fenêtres fixes (C04)

Règles implémentées (module partagé, pur et testé) :

- **Fenêtres temporelles fixes de 60 s**, alignées sur le début de séance :
  seules les fenêtres complètes produisent un échantillon — jamais de
  division par un intervalle court ou irrégulier.
- **Interpolation linéaire** du compteur cumulé entre deux valeurs
  consécutives (approximation documentée : les pas sont répartis
  uniformément sur l'intervalle) : une source condensée ne produit plus de
  pic, la cadence reflète le débit réel de pas sur chaque minute.
- **Ancre implicite** (début de séance, compteur à 0) : les pas avant le
  premier échantillon rapporté sont attribués à l'intervalle initial.
  Exception : si le compteur est déjà non nul à l'instant T0 (compteur
  absolu hérité, ex. total de pas du jour), il est **rebasé sur sa première
  valeur** — seul le débit de la séance est mesurable ; sans ce rebase, la
  première fenêtre calculerait un pic artificiel égal au stock hérité.
- **Fenêtre sans pas** (pause, trou de mesure) : aucun échantillon → la
  courbe **s'interrompt** ; jamais un zéro ni un pic inventé.
- **Normalisation préalable** : tri chronologique, doublons d'horodatage
  conservés sur leur dernière valeur, compteur rendu non décroissant (un
  recule signale une source concurrente ou une re-déclaration ; il est
  écrasé par le maximum courant, jamais divisé).
- Fenêtre finale incomplète : sans échantillon.

## 4. Affichage et repli

- Carte « Cadence (spm) » sur le système de graphiques commun :
  min/moyenne/max, axe global [Distance | Temps], valeur au curseur,
  curseur synchronisé.
- Provenance affichée : « Dérivée par fenêtres de 60 s sur les pas cumulés
  HealthKit (pas/minute réels, pauses interrompues) — estimation documentée,
  jamais présentée comme mesure directe ».
- **Repli** : sans série de pas (séances antérieures au schéma v2), la courbe
  utilise les échantillons bruts du moteur de séance.
- Les statistiques de la séance (moyenne/min/max) sont recalculées sur la
  série fenêtrée lors de l'import et du backfill.

## 5. Comparaison avec Exercice d'Apple

À réaliser sur appareil (course de 13 km réelle) : ouvrir la même course dans
Exercice et comparer la cadence moyenne et la courbe. Attendu : convergence
sur le régime constant (les deux dérivent des pas/minutes réels) ; écarts
possibles en début/fin de course et aux abords des pauses (fenêtres partielles
traitées différemment). L'écart constaté sera consigné dans VALIDATION.md.

## 6. Vérifications

- 4 nouveaux tests hôte dédiés : série condensée sans pic (90 spm constants
  sur 3 échantillons espacés), pause → interruption, recule du compteur
  normalisé, fenêtre finale incomplète sans échantillon.
- Tests importateur existants : cadence dérivée cohérente (900 pas / 10 min
  → 90 spm), idempotence.
- Suite UI simulateur : carte rendue, courbe continue, absence de pic.
- Appareil : comparaison avec Exercice (point 5).
