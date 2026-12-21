# IW-01-C01 — Validation physique

Date : 20 décembre 2026. Appareils : iPhone 16 Pro (iOS 27.x) + Apple Watch Series 7
(watchOS 26.6.1). Chaque point est étiqueté : **VALIDÉ SUR APPAREIL** /
**EN ATTENTE** / **BLOQUÉ**. Les valeurs réelles sont consignées à réception
des rapports de diagnostic et de l'auto-test.

## 1. Installation du build corrigé

| Point | Statut | Preuve |
|---|---|---|
| Build iOS device (Debug, signature auto) | **VALIDÉ SUR APPAREIL** | BUILD SUCCEEDED + `codesign --verify --deep --strict` OK |
| Build watchOS device (Debug, signature auto) | **VALIDÉ SUR APPAREIL** | BUILD SUCCEEDED + `codesign --verify --deep --strict` OK |
| Signature stable (pas de re-confiance requise) | **VALIDÉ SUR APPAREIL** | empreinte comparée : seul le cdhash a changé (binaire modifié), certificat/team/profil inchangés |
| Installation sur l'iPhone (reinstall en place) | **VALIDÉ SUR APPAREIL** | `devicectl device install app` OK ; « App iOS présente sur l'appareil » ; données conservées (même bundle ID) |
| Installation sur la montre (reinstall en place) | **VALIDÉ SUR APPAREIL** | `devicectl device install app` OK ; « app watch présente sur la liste des apps » ; données conservées |
| Profils de provisioning | À surveiller | expiration 22/12/2026 (durée de vie 7 jours équipe personnelle) — reconstruire avant expiration |

## 2. Diagnostic HealthKit sur appareil (`--healthkit-diag`)

Déclenchement par marqueur fichier (`run-healthkit-diag.flag`) dans le conteneur
de chaque app, puis lancement normal. Rapports attendus :
`project-management/deployment/corrective-01/diagnostics/iphone-diag.json` et
`watch-diag.json`.

### iPhone (rapport `diagnostics/iphone-diag.json`, 20/12 ~14:21 + relecture ~14:28)

| Point | Résultat |
|---|---|
| Statuts d'autorisation par type (read) | **denied** pour tous les types capteurs (FC, distance, énergie, puissance, pas, VO2max, HRV, respiration, SpO2, sommeil, date de naissance, routes) ; `HKWorkoutTypeIdentifier.read` = unavailable |
| Lecture des workouts | **OPÉRATIONNELLE** : requête réelle = 60 résultats (plafond atteint), 60 dans la fenêtre 30 j |
| Statut localisation | `authorizedWhenInUse` (rawValue 4) |
| Conséquence | l'historique (qui lit les workouts) n'est PAS bloqué par ces refus ; les refus concernent la lecture directe des échantillons capteurs, non utilisée par le flux historique |

### Watch (rapport `diagnostics/watch-diag.json`, 20/12 ~14:21)

| Point | Résultat |
|---|---|
| Statuts d'autorisation par type (read) | **denied** pour tous les types capteurs (même profil que l'iPhone) ; `HKWorkoutTypeIdentifier.read` = unavailable |
| Lecture des workouts | **OPÉRATIONNELLE** : 14 résultats dans la fenêtre 30 j (vue locale watchOS du store partagé) |
| Statut localisation | `authorizedWhenInUse` (rawValue 4) |

**Constat clé (preuve directe)** : la lecture des workouts fonctionne sur les deux
appareils malgré les statuts « denied » des types capteurs — l'absence
d'historique constatée avant correction ne venait donc PAS d'un refus de lecture
des workouts, mais du crash CR-1 (séances non finalisées) + du bug de doublons
D3a (`is_foreign_source`). Les deux sont corrigés et validés ci-dessous.

**Note de méthode** : un résultat de requête vide ne prouve pas à lui seul un
refus d'autorisation — le rapport consigne les deux (statuts + contenu effectif).

## 3. Auto-test du cycle de vie sur montre (`--auto-test-session`)

Déclenchement par marqueur fichier (`run-auto-test.flag`). Séquence :
démarrage (10 s) → pause (8 s) → reprise (8 s) → arrêt (~20 s de
finalisation). Rapport : `diagnostics/watch-auto-test.json` (20/12 14:23).

| Étape | État moteur observé | Métriques observées |
|---|---|---|
| start | running ✅ | temps actif 9,4 s, distance 0 m (intérieur), FC null (voir note) |
| pause | paused ✅ | temps actif gelé à 9,4 s ✅ |
| resume | running ✅ | temps actif repris (17,6 s) ✅ |
| end | **completed** ✅ | séance persistée : ID 221658D3, durée active 18,4 s, 7 pts GPS, non interrompue, completedAt présent |

**Critère de validation CR-1 : VALIDÉ — aucun crash** pendant tout le cycle
(le crash antérieur survenait ~5 s après le démarrage, au premier lot FC ;
l'app a survécu au cycle complet et la séance est finalisée et persistée).

**Note FC** : `heartRateSampleCount = 0` car la montre n'était pas portée au
poignet pendant l'auto-test (le capteur optique FC nécessite le contact peau ;
la GPS a fonctionné : 7 points). La collecte FC « porté » est prouvée par la
séance manuelle de 14:19 (ci-dessous, 1 échantillon FC collecté) et par les
crashes de 13:51 (la FC était bien collectée avant correction — c'était elle
qui levait l'exception).

### Événement réel de récupération (validation C-2 en conditions réelles)

Pendant l'installation du build corrigé, une séance manuelle a été démarrée
sur la montre à **14:19:47** (portée au poignet : 23 pts GPS + **1 échantillon
FC** en 67 s) ; l'installation a remplacé l'app en cours de séance →
interruption brutale. Au démarrage de l'auto-test (14:23:11), la protection
C-2 a classé ce snapshot orphelin comme **interrompu** (séance 7205F14C,
`isInterrupted = true`, 67 s, données conservées) et la nouvelle séance a pu
démarrer sans conflit. **Aucune perte de données, aucune duplication.**
Cette séance interrompue a bien été synchronisée vers l'iPhone (fichier reçu
14:23 + analyse 14:25).

## 4. Historique des activités (iPhone + Watch)

| Point | Statut |
|---|---|
| HKWorkout iWorkout écrit dans Santé après l'auto-test | **VALIDÉ SUR APPAREIL** : requête HealthKit réelle (diagnostic iPhone 14:28) — workout « iWorkout » 18,7 s du 20/12 13:23:11 UTC présent (B56C4F3F…) |
| Séances iWorkout non réimportées comme externes (fix `is_foreign_source`) | **VALIDÉ SUR APPAREIL** : `foreignCount` passé de 57 à 56 après l'écriture du nouveau workout (il est compté comme « propre », plus comme étranger) ; les 3 workouts des crashes de 13:51 (source « iWorkout ») sont aussi reconnus comme propres |
| Historique Watch alimenté par les séances | **VALIDÉ SUR APPAREIL** (store local) : les 2 séances de 14:19/14:23 persistées dans le store watch (règle des 20 séances respectée) ; affichage visuel EN ATTENTE confirmation utilisateur (onglet Historique) |
| Synchronisation watch→iPhone (manifeste + séance) | **PARTIELLEMENT VALIDÉ** : la séance interrompue 7205F14C est bien reçue et analysée sur l'iPhone (14:23/14:25) ; la séance auto-test 221658D3 attend la republication du manifeste (l'app watch était suspendue, écran éteint — repli prévu par conception : republication au prochain démarrage) |
| Historique iPhone sans doublon | EN ATTENTE : sync complète de 221658D3 + confirmation visuelle |

## 5. Bandeau de récupération (Series 7)

| Point | Statut |
|---|---|
| Aucun chevauchement / troncature des boutons | EN ATTENTE capture |
| Zones de sécurité respectées | EN ATTENTE capture |

## 6. Recette Series 7 — autonomie complète (complément 20/12)

Procédure : `RECETTE-SERIES-7.md` (iPhone **éteint**, Wi-Fi de la montre
**désactivé**). Build du complément installé sur les deux appareils le 20/12
~14:50 (build + codesign OK ; binaire vérifié : historique, écran live 4 pages
et accusés de réception présents).

| Étape | Critère | Résultat |
|---|---|---|
| 1. Historique hors ligne (20 courses, toutes sources, « Actualisé le … », sans doublon) | consultation complète sans iPhone/Wi-Fi | EN ATTENTE utilisateur |
| 2. Démarrage + écran live automatique (4 pages, métriques réelles, « — » si indispo) | live plein écran auto, aucune interruption réseau/météo | EN ATTENTE utilisateur |
| 3. Enregistrement écran verrouillé (3–5 min) + retour sur l'écran live à la réouverture | distance progresse en veille | EN ATTENTE utilisateur |
| 4. Pause / reprise / arrêt avec confirmation | arrêt impossible sans confirmation | EN ATTENTE utilisateur |
| 5. Persistance locale sans téléphone (redémarrage app → séance en tête d'historique) | aucune perte | EN ATTENTE utilisateur |
| 6. Synchronisation après reconnexion (iPhone rallumé) | séance sur iPhone + Santé, sans perte ni doublon | EN ATTENTE utilisateur |

### Retours utilisateur déjà obtenus (build précédent, avant le complément)

- Séance lancée sur la montre portée : **FC visible en direct** (quelques
  secondes de décalage) — collecte FC validée en conditions réelles, aucun
  crash (CR-1).
- Défauts signalés (corrigés par le complément C-8/C-9/C-10, à revalider en
  recette) : métriques incomplètes sur l'écran live, pas de bouton d'arrêt
  accessible, écran live non automatique, séance absente de l'historique
  watch après arrêt depuis l'iPhone.

## 7. Installation depuis l'app Watch (blocage 99 %)

| Point | Statut |
|---|---|
| Tentative d'installation FRAÎCHE depuis l'app Watch sur le build corrigé (app préalablement désinstallée de la montre, données déjà mirroirées sur l'iPhone) | **TOUJOURS BLOQUÉE** (20/12 ~14:35) : le cercle de progression atteint 100 %, puis le bouton « Installer » réapparaît sans aucune installation effective ; vérifié par la suite : l'app n'est pas présente sur la montre (`device info apps`) |
| Capture du refus exact (journaux système iPhone) | **NON OBTENUE — outil défaillant dans cet environnement** : `devicectl device sysdiagnose` ET `devicectl diagnose` échouent tous les deux (CoreDeviceCLISupport.DiagnoseError 0, archives vides de 444 o) ; `log show/collect` sans option appareil. Alternative GUI disponible pour l'utilisateur : Xcode → Fenêtre → Appareils et simulateurs → console de l'iPhone pendant une nouvelle tentative (filtre « iworkout » / « appconduit ») |
| Contournement | **VALIDÉ SUR APPAREIL** : installation directe Mac → montre via devicectl (`./scripts/deploy-devices.sh install`) — réutilisée à 14:38 pour restaurer l'app après le test (installation OK, bundle présent) |
| Conclusion | **NON DÉCLARÉE RÉSOLUE** (conformément au mandat). Cause racine : aucun profil de plateforme watchOS ne peut être émis en équipe gratuite sous Xcode 27.3 (preuve RefWatch, `CAUSES-RACINES.md` CR-2) ; la seule issue durable est un compte développeur payant (profil watchOS émis automatiquement par la signature automatique) |
