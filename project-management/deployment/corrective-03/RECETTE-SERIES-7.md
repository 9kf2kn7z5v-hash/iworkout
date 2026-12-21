# IW-01-C03 — Recette physique Series 7 (utilisateur)

Date : 20 décembre 2026. Appareils attendus : iPhone + Apple Watch Series 7
(41 ou 45 mm). Objectif : valider la fiche de détail unifiée dans les 5 cas du
mandat. Chaque point est à cocher ; les captures demandées vont dans
`project-management/deployment/corrective-03/captures/`.

## 0. Installation du build C03

```
./scripts/deploy-devices.sh all
```

- Montre éveillée et déverrouillée pendant l'installation.
- La signature n'a pas changé d'identité (cdhash seul) : aucune re-confiance
  développeur requise.
- Attention : les profils expirent le 22/12 — refaire le build avant cette date
  si la recette est différée.

Rappel d'usage : Historique → toucher une ligne ouvre la fiche de détail
complète (même fiche pour toutes les sources). Le haut de la fiche s'affiche
immédiatement ; les sections avancées (splits, tracé, météo) peuvent afficher
quelques secondes « Analyse en cours… » avant de se compléter.

## Cas 1 — Séance enregistrée avec iWorkout

Enregistrer (ou réutiliser) une course avec l'app iWorkout sur la montre, puis
l'ouvrir depuis l'Historique.

| Point attendu | OK ? |
|---|---|
| En-tête : date complète, badge « iWorkout », distance en grand (ou durée si indoor) | ☐ |
| Résumé : durée active, allure moyenne, calories (+ pauses si > 0) | ☐ |
| Allure : moyenne, meilleur km, vitesses moy./max. | ☐ |
| Cardio : FC min/moy./max., courbe, temps par zone colorés | ☐ |
| Performance : splits kilométriques (+ fraction finale), VO2max daté OU mention indisponibilité | ☐ |
| Biomécanique : cadence, longueur de pas, puissance (moy./max.) | ☐ |
| Altimétrie : dénivelés +/−, altitudes min/max, profil | ☐ |
| Météo : observation enregistrée pendant la séance (origine affichée) OU archive identifiée comme telle | ☐ |
| Parcours : carte + tracé + précision GPS | ☐ |
| Aucun texte tronqué ni chevauchement (sur 41 mm ET 45 mm si possible) | ☐ |

**Capture** : `captures/cas1-iworkout.png` (une par section si besoin, ex.
`cas1-iworkout-cardio.png`).

## Cas 2 — Séance enregistrée avec l'application Exercice d'Apple

Enregistrer une course avec l'app « Exercice » d'Apple (montre ou iPhone),
attendre la synchronisation Santé, ouvrir la ligne depuis l'Historique.

| Point attendu | OK ? |
|---|---|
| Badge source = nom de l'app d'origine (ex. « Exercice »), même fiche que le cas 1 | ☐ |
| Résumé/allure issus des statistiques embarquées de l'activité | ☐ |
| Courbe cardio + zones complétées après enrichissement Santé (quelques secondes) | ☐ |
| Tracé GPS présent si la route était enregistrée | ☐ |
| VO2max : mesure Santé datée, valeur sans date avec mention explicite, ou indisponibilité signalée | ☐ |
| Biomécanique : absence signalée proprement si non mesurée par cette app | ☐ |
| Météo : archive historique identifiée comme telle (jamais la météo actuelle) | ☐ |

**Capture** : `captures/cas2-exercice-apple.png`.

## Cas 3 — Séance importée depuis une autre application

Réutiliser une activité créée par une tierce application présente dans Santé
(ex. Strava, Nike Run Club…), ouverte depuis l'Historique.

| Point attendu | OK ? |
|---|---|
| Même fiche unifiée, badge source correct | ☐ |
| Splits kilométriques calculés depuis le tracé (si tracé disponible) | ☐ |
| Données absentes (cadence, puissance…) signalées, jamais inventées | ☐ |
| Précision GPS affichée (moyenne/pire) | ☐ |

**Capture** : `captures/cas3-autre-app.png`.

## Cas 4 — Données partielles

Ouvrir une activité courte/incomplète (ex. séance indoor sans GPS, ou activité
de quelques minutes).

| Point attendu | OK ? |
|---|---|
| Aucune section ne plante ni ne masque une donnée absente (« — » / mentions explicites) | ☐ |
| Tracé absent → mention « Aucun tracé enregistré » | ☐ |
| Courbe cardio absente → mention explicite | ☐ |
| Météo indisponible → mention explicite (jamais remplacée par la météo actuelle) | ☐ |

**Capture** : `captures/cas4-donnees-partielles.png`.

## Cas 5 — Consultation sans iPhone ni réseau

1. Ouvrir au moins 2 détails complets (cas 1 ou 2) avec iPhone connecté : les
   analyses/enrichissements sont mis en cache.
2. Éteindre l'iPhone (ou mode avion sur les deux) et attendre 1–2 min.
3. Rouvrir l'Historique sur la montre seule, puis ouvrir les mêmes séances.

| Point attendu | OK ? |
|---|---|
| L'historique s'ouvre immédiatement (pas de ralentissement) | ☐ |
| Le détail s'affiche en complet depuis le cache (analyse, tracé, cardio) sans réseau | ☐ |
| Aucune erreur bloquante ; sections réellement indisponibles signalées proprement | ☐ |
| Au retour de l'iPhone : pas de doublon ni de perte de séances | ☐ |

**Capture** : `captures/cas5-sans-iphone.png` (détail affiché hors ligne).

## Anomalies éventuelles

Consigner ici (ou dans un message) tout écart : séance concernée (date + source),
section, comportement observé, capture associée. Ne pas réinstaller entre deux
cas pour conserver les traces.
