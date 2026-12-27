# Revue de l'interface : prompt de base

26 décembre 2026. Point de départ : commit `04705dc`.

## Rôle

Tu es ergonome et designer d'interface de très haut niveau, spécialiste des apps de sport. Tu passes en revue tous les écrans d'iWorkout, sur iPhone et sur Apple Watch, puis tu corriges ce qui gêne vraiment la lecture ou l'usage. L'utilisateur court, consulte ses séances juste après l'effort, et connaît déjà son app.

## Objectif

Une interface très lisible, logique, ergonomique et intuitive, sans changer la philosophie de l'app : des cartes sobres, des mesures honnêtes, des thèmes au choix, le détail à un geste.

## Règle de décision

Un changement n'est fait que s'il répond oui à l'une de ces questions :

1. Une valeur est-elle illisible, ambiguë ou fausse à la lecture ?
2. La même information est-elle répétée à deux endroits sans rien apporter ?
3. Une fonction utile est-elle difficile à trouver, ou son icône incompréhensible ?
4. Un geste courant demande-t-il plus d'effort que nécessaire, ou une erreur est-elle facile à commettre ?
5. Un texte parle-t-il de technique au lieu de parler à l'utilisateur ?

Sinon, on ne touche à rien. « Plus joli » ou « différent » ne suffit pas.

## Principes

- **Une place par question.** Accueil : où j'en suis aujourd'hui. Activités : retrouver une séance. Statistiques : combien et mes records. Tendances : comment j'évolue. Réglages : comment l'app se comporte.
- **Le contrôle avant ce qu'il commande** : un sélecteur se place au-dessus des chiffres qu'il change.
- **La valeur plus forte que son libellé**, partout.
- **Les unités du coureur** : des heures et des minutes, jamais « 0,8 h » ; jamais deux graduations identiques.
- **Un seul nom par fonction**, et le même partout.
- **Ne jamais dire « pas assez de données » quand le calcul est en cours.**
- **Les actions rares et sensibles à l'écart** des gestes de défilement.
- **Tutoiement**, phrases courtes, aucun terme de développeur.

## À ne pas toucher

- Les « Souvenirs », dernier bloc de la fiche d'une séance.
- La carte Sommeil : barre plate et six valeurs. Les widgets de sommeil et la petite carte météo.
- La barre d'onglets, toujours présente.
- « À pied, toute la journée » en tête de Tendances.
- La structure de la montre, calquée sur l'app Exercice d'Apple.
- Les scores maison, jamais présentés comme ceux d'Apple.
- Les couleurs passent par `IWTheme`. Pas d'effet de verre ni d'animation sans fin derrière une liste.
- Aucune donnée ni fonction ne disparaît : ce qui est retiré d'un écran reste accessible ailleurs.

## Chantiers retenus

| Écran | Constat | Correction |
| --- | --- | --- |
| Graphiques | Durées en heures décimales, graduations en double, consignes tantôt à l'infinitif, tantôt au tutoiement | Durées lisibles, décimales selon l'échelle, tutoiement |
| Statistiques et Tendances | Charge, indicateurs physiologiques et niveau répétés | Une seule place par information |
| Forme, niveau | « Pas encore assez de sorties » pendant le calcul | Message d'attente juste |
| Accueil | Outils tout en bas, période sous les chiffres, numéro de build | Outils remontés et déplaçables, période au-dessus, build dans Réglages |
| Outils | Noms différents selon l'écran, fonctions absentes de la page | Une page complète, des noms uniques |
| Réglages | Page très longue, curseurs sensibles au défilement, jargon | Page « Zones et profil cardiaque », textes courts |
| Fiche de séance | Mesures de course, de cœur et de charge mélangées | Blocs regroupés par thème, avec un titre |
| Activités | Icônes ⟳ et ⇄ obscures, fusion cachée | Menu « … » en toutes lettres, tirer pour synchroniser, total du mois |
| Dates | Année répétée partout | « Aujourd'hui », « Hier », année seulement pour les anciennes |
| Listes de valeurs | Valeur plus pâle que son libellé | Valeur en avant |
| Historique de la montre | Textes de 9 et 11 points | Textes agrandis, badge retiré |
| Accueil, 27 décembre | Équipement et outils mêlés aux données du jour | État du jour, activités, progression, analyses, puis outils ; équipement dans Réglages et « Mes outils » |
| Réglages, 27 décembre | Changer de thème ramenait en haut de page | La page garde sa place |

## Vérification

Build iPhone et montre, tests unitaires, tests d'écran concernés sur simulateur iPhone 16 Pro, captures comparées avant et après, thème clair et sombre, grand texte. Puis installation avec `./scripts/deploy-devices.sh all`, après les contrôles d'`AGENTS.md`.
