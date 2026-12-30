# Suivi du chantier iWorkout

État au 25 décembre 2026, 0 h 55. Les deux applications compilent et les 529 tests unitaires passent. La version installée sur l'iPhone et l'Apple Watch date d'avant la refonte de l'éditeur de séances. Le chantier n'est **pas terminé**.

- Base : la copie `Documents/ChatGPT/iworkout/app` (b1ad060) et son brouillon non compilé, la version la plus récente.
- Travail : branche `feature/iworkout-evolution`, dans `.claude/worktrees/iworkout-evolution`. Aucun commit, aucun envoi.
- Ancien dossier intact, sauvegardé sous `refs/backup/avant-evolution-20261224`.

## Par phase

| Phase | État | Fait | Reste |
|---|---|---|---|
| 1. Audit | Fait | Copies comparées, causes des défauts trouvées | |
| 2. Défilement sur les graphiques | Fait | Surface tactile commune, vérifiée au simulateur | |
| 3. Graphiques vides | En cours | États « chargement », « pas de données », « erreur » sur l'iPhone | Éditeur, sommeil, journal, montre ; revoir les onglets Stats et Tendances |
| 4. Records et projections | Écrit, testé | Distances et durées demandées, segments interpolés, cinq repères distincts | Contrôler le détail d'un record à l'écran |
| 5. Chargement progressif | Fait sur iPhone | Index persistant, sections indépendantes | Historique et détail sur la montre ; mesurer le lancement |
| 6. Comparatif | Fait | Gammes et services demandés, sources officielles liées, état d'iWorkout, ordre conseillé (`COMPARATIF-SPORT.md`) | Manuels consultés par extraits, pas lus en entier |
| 7. Éditeur | Fait | Découpe, arrêts, fusion, versions, course officielle, type de sport, comparaison avant/après avec carte | |
| 8. Entraînements structurés | Partiel | Choix et page guidée sur la montre, envoi depuis l'iPhone, voix, réglages, bilan fondé sur les étapes courues, cible progressive réglable, déroulé en une seule liste avec glisser-déposer entre séries | Essai réel de l'envoi, des vibrations et de la voix |
| 9. Métriques | Écrit, vu au simulateur | Niveau, charge, forme, efficacité, technique, terrain, fiches explicatives | Mode sombre, grands caractères |
| 10. Parcours | Fait | Relief, pentes, montées, boucles par distance ou durée, énergie, eau et glucides, vent, bibliothèque | Revêtement indisponible dans Plans |
| 11. Partenaire virtuel | Fait au simulateur | Dernier kilomètre, effort nécessaire, prochaine montée, retour au départ sur la montre | Essai en course réelle |
| 12. Observations | Écrit, vu au simulateur | Observations chiffrées, carte « Dans ton historique » | |
| 13. Personnalisation | Partiel | Accueil modifiable, bibliothèque d'explications | Bilans, unités impériales partout |
| 14. Vérification | Fait sur iPhone | Tests de calcul, tests d'interface réécrits pour les écrans actuels, passage de 28 écrans en mode sombre, installation | Longues séances réelles ; montre mise de côté |

## Demandes du 25 décembre

- iPhone : icône météo, carte dans la liste, favoris (étoile, filtre, carte d'accueil), graphique du sommeil refait, story avec éléments à cocher, corrections et enregistrement dans Photos. Vus au simulateur, clair et sombre.
- Équivalent plat : distance + 10 m par mètre de D+ (km-effort). L'allure équivalente garde le modèle de Minetti.
- Montre : structure de l'app Exercice d'Apple (commandes à gauche, mesures au centre, musique à droite), course en extérieur et sur tapis, décompte, anneaux d'Apple, dénivelé, puissance. Deux séances complètes enregistrées au simulateur.
- Boussole : le cap vient de `CLLocationManager`, comme la boussole native. L'ancien calcul par inclinaison est supprimé. Le simulateur n'a pas de capteur de cap : à contrôler sur la vraie montre.
- Vent : repère bleu dans l'anneau noir, du côté d'où il vient. Données Open-Meteo.
- Écran de 41 mm contrôlé dans une zone réduite, pas sur l'appareil. Montre de l'utilisateur : Series 7 cellulaire.

## Musculation, mannequins et départ de course (28 décembre)

- Musculation : choix des muscles sur la montre avant et pendant la séance, une touche pour lancer ou finir une série, repos chronométré, répétitions et kilos facultatifs. Sur l'iPhone : muscles travaillés, déroulé, effort et repos, séries, progression, semaine, correction. Modèle dans `StrengthLog.swift`, calculs dans `StrengthReport.swift`, corrections dans `StrengthStore.swift`.
- Mannequins homme et femme (`Mannequin.xcassets` et `MannequinDrawing.swift`, refaits le 30 décembre), au choix dans Réglages › Entraînement. Dans l'éditeur, toucher un muscle le choisit.
- Écran « Prêt » avant la course, le tapis et la marche (`ReadyView.swift`) : signal GPS et fréquence cardiaque en direct. Le cœur n'arrive qu'avec une session Santé réellement lancée (`HKWorkoutSession.prepare()` ne donne aucune mesure) ; elle tourne sans collecte, puis le départ la reprend. Fermeture après 5 minutes sans départ.
- Coins de l'écran : alertes (cloche) et écrans, avant le départ et sur la page des commandes. Choix gardés sur la montre (`SessionAlert`) : kilomètre, segments guidés, zone, départ/pause/fin, changement d'écran, bandeau.
- Fin de séance : vibration dès la touche « Terminer », puis à la confirmation, sans attendre Santé.
- Écran qui s'éteint : aucune fonction de watchOS ne permet à une app de prolonger l'éclairage. Option « Grands chiffres » quand le poignet est baissé, et rappel du réglage de la montre.
- À contrôler en course réelle : force des vibrations, GPS et cœur avant le départ, écran atténué.

### Crash au départ d'une course et plage de VFC (28 décembre, soir)

- Crash sur watchOS 26.6.1 au lancement d'une course : l'accueil de la montre liait sa pile à une liste (`NavigationStack(path:)`) tout en ouvrant l'écran de départ par `navigationDestination(item:)`. watchOS 26 retirait alors plus de pages que la liste n'en contenait. watchOS 27.3, seul simulateur installé, ne plante pas. L'écran de départ et le choix des muscles sont maintenant hors de cette pile, et plus aucune pile de la montre n'utilise `path:`. **Ne pas remélanger les deux.**
- VFC : `iOS/VariabilityRange.swift` situe la valeur dans la plage habituelle (60 jours, `PersonalBaseline`), du rouge au vert. Visible dans la fiche VFC, l'Énergie du jour et la page Sommeil. Une valeur de journée n'est pas comparée ; une séance de plus de quatre mois est comparée à la plage actuelle.
- Montre, page des commandes : les réglages du coin ne touchent plus les boutons.
- Changement de page : un seul signal `.start` (`StrongHaptic.page()`) au lieu de celui des notifications. Ressenti à juger au poignet, le simulateur ne vibre pas.
- Poids d'une série : 1 kg par cran ou par toucher (`CrownDial`, testé).
- Page d'une activité : la musculation a sa propre page (`strengthLayout`), séparée des autres sports (`sessionLayout`). Ordre : travail, coût, progression, récupération.
- Accueil d'origine : météo, énergie, sommeil, condition, progression, charge, observations ; les autres cartes sont masquées.
- Carte météo : ciel animé selon le temps et la hauteur du soleil (`WeatherSky`, `SkyLight`). Immobile en économie d'énergie, avec « Réduire les animations » ou hors de l'écran. Essais : `--demo-sky wmo-61 --demo-light day|golden|night`.
- Montre plus visuelle : muscle en gros plan sur les tuiles et pendant la série, anneau de repos, silhouette face et dos au résumé, barres de signal GPS avant le départ (`WatchFigure.swift`). Le mannequin homme ou femme est transmis par `AppSettings.mannequin`.

### Export, mesures et revue générale (28 décembre, soir)

- HealthFit 12.17.5 se ferme en ouvrant la séance du jour. Les quatre rapports pointent le même endroit de son propre code, sans symboles : **cause non prouvée**. La séance dans Santé n'a pas été modifiée. HealthFit ne tourne pas au simulateur.
- Strava sans HealthFit : l'envoi direct demande un compte développeur et un relais, absents de cette version. L'écran « Exporter vers Strava » crée le fichier GPX et mène à la page d'import de Strava.
- GPX : une portion par segment entre les pauses, points hors séance écartés, fréquence cardiaque, cadence et puissance au relevé le plus proche (8 s au plus). Contrôlé sur la séance réelle de 13 km.
- Dénivelé (`ElevationAnalyzer` version 7, `ElevationGainTracker` en direct) : altitudes lissées sur 20 s selon leur précision. La séance réelle affichait 135 m sur la montre et 0 m sur l'iPhone ; les deux donnent maintenant environ 22 m. Un baromètre serait plus précis, mais demande une nouvelle autorisation.
- Vitesse maximale (`SpeedPeak`) : capteur d'abord, sinon fenêtre de 20 s. Cadence en direct : fenêtre glissante de 12 s.
- Moteur de la montre : positions antérieures au départ ou à la reprise refusées, pause distinguée d'une perte de GPS, séance modifiée sur place au lieu d'être recopiée à chaque mesure, capteurs coupés si une récupération échoue.
- Synchronisation : une commande de l'iPhone n'agit que sur la séance qu'elle vise ; une séance reçue s'enregistre hors du fil d'affichage.
- iPhone : « Arrêter » demande confirmation dans le suivi en direct. Montre : pastille « PAUSE » et chronomètre atténué pendant une pause ; après une heure, le chronomètre se redessine 4 fois par seconde au lieu de 20.
- Montre, historique et fiche : la musculation affiche son nom et ses séries au lieu d'une distance vide ; durée active partout ; l'essentiel avant la carte ; plus de cartes « indisponible » en salle.
- Observations : après une coupure, « Tu reprends après une période calme » remplace un pourcentage absurde (1 266 % vu au simulateur).
- Vérifié : 688 tests de calcul ; 59 tests d'interface, dont un échec isolé (`testFilterFindsThenClears`) repassé 3 fois sur 3 ; course complète avec pause au simulateur de montre. Installée sur place sur l’iPhone et la montre le 28 décembre à 23 h 39 ; la montre a ouvert l’app, l’iPhone était verrouillé. Reste à juger au poignet pendant une vraie sortie.
- **HealthFit et la course** (29 décembre) : la course du 28 contient dans Santé une mesure de puissance commencée 1,9 s avant le départ. Les courses de l'app Exercice n'en ont aucune, les marches n'ont pas de puissance. C'est la cause la plus probable du plantage de HealthFit (`brk` avec un indice à -1), à confirmer sur la prochaine course. Les cinq mesures propres à la course ne sont plus gardées que si elles commencent après le départ (`HealthKitWorkoutService.start`). La course du 28 n'est pas modifiée.
- **Comparer les séances de Santé** : lancer l'app iPhone avec `--workout-comparison` écrit `diagnostics-workouts.json` (lecture seule, environ 30 s par séance, app au premier plan).
- **Corriger les séances** (`iOS/WorkoutRepair.swift`, Réglages > Santé) : trouve les séances iWorkout dont une mesure de course commence avant le départ et ajoute une copie corrigée (clé `iWorkoutCopieDe`). Santé ne rattache pas à une séance d'iWorkout les mesures écrites par la montre : elles sont réécrites depuis le départ exact, puis relues (nombre de valeurs, tracé, totaux du jour). L'originale n'est effacée qu'après confirmation. **Piège** : iOS 27 ne semble garder que les droits de la dernière demande ; sur l'iPhone, toujours passer par `HealthKitAuthorization.request_access` avec la liste complète. Vérification : `--repair-list` (lecture seule), `--repair-copy`, `--repair-undo`. Copie complète de la course du 28 créée sur l'iPhone le 29 décembre à 01:28 (même durée, mêmes totaux, 1 940 points, une seule valeur de puissance écartée, totaux du jour inchangés). Effet sur HealthFit pas confirmé.
- **Préparation de l'historique** (`iOS/HealthKitBatchReader.swift`, `ReadingBatches`) : Santé est lue par lots de 20 séances, cinq lots à la fois. Mesuré sur l'iPhone 16 Pro, chaud : 1,4 séance/s une par une, 3,0 par lots. 25 séances sur 25 identiques à une lecture seule. Banc de mesure : `--history-benchmark` (`--costs` pour le temps par type).

## Retouches de la montre et suppression dans Santé, installées le 26 décembre à 0 h 01

- Abandon sur la montre (26 décembre) : l'iPhone reçoit maintenant la fin de séance (`discard_session` ne publiait rien). La fin est remise en file si l'envoi direct échoue, et `LiveSessionSnapshot.supersedes` écarte les messages en retard.
- Vibrations (26 décembre) : départ, pause, reprise, fin et erreur (`WorkoutEngine.vibrate`, au changement d'état réel, donc aussi depuis l'iPhone), abandon, changement d'écran vertical, début et arrêt du son sur l'écran de musique. Celui-ci appartient à Apple et ne transmet pas ses touches : la vibration suit le son, avec un court décalage. `StrongHaptic` : signal de notification, le plus fort de watchOS, 1 fois (écran, musique, décompte), 2 fois (départ, reprise), 3 fois (pause, fin, abandon, erreur) ; les signaux `.click`, `.start` et `.stop` ne se sentaient pas.
- Zones cardiaques : repère blanc au-dessus de la zone en cours, placé selon la FC ; zone active plus lumineuse, les autres atténuées.
- Boussoles : la vitesse affichée est celle des rafales. Sans rafale fournie, le vent moyen est affiché avec « VENT ». La donnée « Vent » des écrans de mesures reste le vent moyen.
- Flèche du vent redessinée (aiguille à deux facettes), sur les deux boussoles.
- Toucher la pastille de zone, ou la jauge en musculation, ouvre l'écran des zones s'il n'est pas masqué.
- Marche : temps, distance, FC et les trois anneaux natifs (`rings`) avec « fait/objectif » à droite, sans libellé ni boussole.
- Allures : libellés raccourcis en « ALL. ACTU » et « ALL. MOY ».
- Données « Les trois anneaux » (`rings`) et « Anneau Bouger » (`moveRing`, « 412/600 (68 %) ») au choix pour tous les sports ; cœur qui bat à la place du libellé de FC.
- Suppression d'une séance : sa copie et son tracé sont aussi effacés de Santé, donc de Forme (`HealthSessionDeleter`). L'iPhone et la montre essaient chacun ; `PendingHealthDeletions` garde la demande jusqu'à la réussite. Réglages › Santé propose d'effacer les copies des séances supprimées avant cette version. Une séance d'une autre app ne peut pas être effacée par iWorkout.
- Réglages : l'iPhone les renvoie à chaque ouverture et quand l'app est réinstallée sur la montre (`SyncCoordinator`).
- Déploiement : une vieille app de montre restait dans `PlugIns/` de l'app iPhone. `deploy-devices.sh` repart d'un bundle neuf et refuse toute copie en trop.

## Écrans de la montre (25 décembre, soir)

- « … » d'un exercice : page d'options (démarrer, séances guidées, écrans prévus), pour les quatre sports. Avant, le bouton ne menait qu'aux séances guidées, donc à une page sans choix quand l'iPhone n'en avait envoyé aucune.
- Réglages › Apple Watch (`iOS/WatchSettings.swift`) : par sport, écrans affichés, ordre, données (5 au plus), mini boussole, écrans ajoutés, retour à l'origine. Les réglages des séances guidées y sont regroupés.
- Modèle : `Shared/Models/WatchScreen.swift`, enregistré dans `AppSettings.watchLayouts`. Un écran ou une donnée inconnus de la montre sont ignorés.
- Montre : `MetricsPage` dessine toute donnée ; `LiveWorkoutView` suit la liste reçue.
- Mini boussole redessinée : repère fixe pour la direction de course, nord et vent sur la couronne, chiffre seul au centre.
- Non vérifié : l'envoi iPhone → montre des écrans, resté sans effet entre simulateurs. À contrôler sur les vrais appareils.

## Défauts connus

- Séance : les deux dernières étiquettes de kilomètres se chevauchent sur l'axe.
- Séance : « Facile » désigne deux découpages différents dans deux cartes voisines (temps d'effort et part de la charge).
- Éditeur de séances : au simulateur, le premier appui sur une ligne juste après un glisser est ignoré par la liste d'iOS ; le second fonctionne. À revoir sur l'iPhone.
- Parcours : la stratégie par kilomètre ajoute des points sans altitude, le profil devient indisponible.
- Tests d'interface : `performance-lab` est devenu `session-comparison` ; les tests 08 et 14 visent des commandes disparues.
- Montre : numéro de version absent de `project.yml`, donc différent de celui de la complication.
- Montre : modes « entraînement » et « audio » déclarés comme le demande la documentation d'Apple ; voix et vibrations jamais essayées sur une vraie montre.

## Choix de calcul à connaître

- Projections : pondérées par la forme, le volume et la fatigue, jamais plafonnées aux records.
- TRIMP femmes : constante corrigée de 0,60 à 0,86.
- Réserve au-dessus du seuil : modèle W′ différentiel appliqué à la vitesse corrigée de la pente.
- Fond et fatigue : moyennes normalisées, pour ne pas comparer un historique récent à un passé supposé sans entraînement.
- Constantes du modèle marathon de Vickers et Vertosick : confirmées seulement par un calculateur tiers.
- Références citées dans `MetricGuide` et non relues à la source : Monod et Scherrer, Hughson, Riegel, Impellizzeri, Foster, Seiler, Hirshkowitz, Friel, Minetti, Morton, Banister, Skiba.

## Reprendre

1. Parcours, partenaire virtuel, éditeur de courses.
2. Comparatif.
3. Tests d'interface, mode sombre, grands caractères, longues séances.
4. Installer sur place avec `scripts/deploy-devices.sh`, sans jamais désinstaller l'application.

## 25 décembre 2026 — séance, vidéo, fusion, tendances, icône

- Séance : un seul bouton Options ; vidéo du parcours (Plans ou Satellite, 10/15/30 s) ; météo réduite, une observation Open-Meteo lue est définitive.
- Activités : appui long, sélection multiple, fusion réversible. Les originales sont masquées (`merged-activities`), jamais modifiées.
- Accueil : « Énergie du jour » (estimation : 3 points par heure d'éveil, plus les séances), « Condition physique ».
- Historique : une séance illisible attend avant d'être relue ; un rafraîchissement ne relance plus la passe ; cache déplacé hors du dossier que le système peut vider.
- Tendances : volumes calculés sur tout l'historique Santé, tous sports ; ancienne période à gauche ; cartes triées par temps ; kilomètres à pied de toute la journée.
- Icônes : 13 au choix dans Réglages › Icône de l’app (`iOS/AppIconPicker.swift`). Originaux dans `Brand/icones`, catalogues écrits par `scripts/prepare-app-icons.py`. « Sentier » est l’icône par défaut et celle de la montre (watchOS n’accepte pas d’icône au choix).
- Non vérifié : lecture de la marche et vidéo d'une vraie séance sur l'iPhone physique (vérifiées au simulateur, données de démonstration).
- Montre : mini boussole sur le premier panneau (haut = direction de course GPS, cap du capteur à l'arrêt), vent annoncé FACE / DOS / GAUCHE / DROITE avec arc et flèche colorés, aussi sur la page boussole.

## 25 décembre 2026 — étapes 1 à 4, sommeil, design liquide

- Sommeil : quatre phases seulement. Quand deux appareils se contredisent, celui qui a mesuré le plus de phases fait foi. Un sommeil sans phase dans Santé reste compté dans le total et signalé par une phrase, jamais dessiné.
- Tests d'interface : une base commune (`ScreenCase.swift`) et cinq classes lançables en parallèle.
- Design liquide : validé, puis étendu à toute l'app (section suivante).

## 25 décembre 2026 — thèmes, air, souvenirs, marche, musculation, musique

- Thèmes (`iOS/AppLook.swift`) : design Simple ou Liquide, six palettes (Classique, Orchidée, Lagon, Forêt, Corail, Indigo), clair / sombre / système. Tout passe par `IWTheme` : ne pas écrire de couleur en dur dans un écran.
- Air et pollens (`Shared/Weather/AirQualityService.swift`) : Open-Meteo, Europe seulement pour les pollens. Météo et air sont écrits à côté de la séance et ne sont plus redemandés. Position envoyée au centième de degré.
- Vent de face (`Shared/Metrics/WindExposure.swift`) : tout ce qui n'est pas dans le dos compte comme de face.
- Commentaire et photos : `iOS/SessionMemories.swift` et `SessionPhotoStore.swift`. Le commentaire est celui du journal.
- Export « Photo » : `iOS/SessionPicture.swift`. La fiche est redessinée hors écran avec `isPrinted`, qui retire tout ce qui se touche.
- Montre : `WorkoutSport` (course, tapis, marche, musculation) choisit les capteurs, les pages et le nom enregistré. La musculation n'a ni GPS, ni distance.
- Musique : la montre envoie un instantané toutes les 5 s, l'iPhone répond avec le titre de l'app Musique. `MediaRecorder` en fait des écoutes, `MediaPace` compare chaque écoute au reste de la séance. Les autres apps ne donnent pas leur titre.
- Montre, vitesse : copie de secours écrite hors du fil d'affichage toutes les 15 s, historique en résumés, une séance complète n'est lue qu'à l'ouverture de sa fiche. Un instantané n'est plus mis en file quand l'iPhone est absent.
- À vérifier en vrai : titre lu pendant une séance (le simulateur n'a pas l'app Musique), marche avec boussole, intensité en musculation.

## 25 décembre 2026 — fluidité, recherche, météo de tout l'historique, suppressions

- Design liquide : le fond animé derrière du verre réel occupait 58 % d'un cœur au repos. Le fond est maintenant une image dessinée une fois par palette, les cartes sont peintes (`CardSurface`), rien ne bouge au repos : 0 %. Ne pas remettre de `glassEffect` ni d'animation sans fin derrière une liste.
- Relief : ombre légère et filet sous chaque carte, dans tous les thèmes.
- Météo, air, pollens, commune (`iOS/ConditionsCenter.swift`) : tout l'historique est complété en arrière-plan, du plus récent au plus ancien, une seule demande par activité, réponse écrite sur le disque. Sans parcours GPS, le lieu est inconnu : rien n'est demandé ni supposé.
- Suppressions (`HealthDeletions`) : une séance dont l'original n'est plus dans Santé est masquée partout, jamais effacée. Rien n'est conclu si Santé ne montre aucune activité (accès refusé). Interrupteur dans Réglages.
- Recherche (`ActivityFilter`, `iOS/ActivityFilterSheet.swift`) : remplace l'onglet Favoris et porte sur tout l'historique.
- Le bouton d'import Santé est retiré : l'import est automatique au démarrage, et fait aussi par le bouton d'actualisation.
- VFC de la fiche : moyenne SDNN de la nuit précédente, à défaut des 24 heures avant le départ.

## 25 décembre 2026 — animations, finesse, corail, défilement de la fiche

- Défilement (sonde `iOS/ScrollProbe.swift`, builds DEBUG seulement, `--probe nom`), images perdues en 10 s au simulateur : fiche liquide 89 → 4, fiche simple 39 → 3, liste liquide 18 → 7. Non mesuré sur l'iPhone.
- Cause principale : le liseré en dégradé des cartes, repeint par le processeur. Ne pas remettre de dégradé sur le contour d'une carte. Les blocs de la fiche sont construits un par un après l'ouverture (`SessionOverview.block`), et non pendant le défilement.
- Animations : `on_sight` se déclenche quand la vue est réellement visible, contrairement à `onAppear`. `iw_draw()` et `Arrival` servent dans les deux designs ; rien ne bouge avec « Réduire les animations » ni dans une image exportée (`isPrinted`).
- Barre d'énergie : vagues confiées à Core Animation, sans fin tant que la carte existe, 0 % de processeur pour l'app au repos. C'est la seule animation continue autorisée.
- Finesse : cartes, barres, traits, badges et grands nombres réduits (`IWTheme`).
- Couleurs : toutes les teintes sont en Display P3, le corail sombre est plus saturé. L'écart entre simulateur et iPhone n'a pas pu être mesuré.

## 25 décembre 2026 — versions des systèmes, carte sommeil, carte plein écran

- Versions watchOS et iOS par séance (`Shared/Models/SystemVersions.swift`, `iOS/SystemVersionsCenter.swift`) : écrites dans `system-versions.plist`, jamais remplacées une fois connues. Montre : version notée par iWorkout, sinon celle que Santé attache à l'activité ou à la fréquence cardiaque de la séance. iPhone : version attachée aux pas comptés ce jour-là ; la version actuelle ne sert que pour une séance du jour même. Une version introuvable n'est pas affichée.
- Carte sommeil de la fiche : nuit précédente seulement, durées et quatre mesures (FC, VFC, respiration, SpO₂). Nuit suivante, température du poignet et écarts habituels sont dans le détail.
- Carte plein écran : grand badge de vent, icône de localisation pour recentrer sur le parcours.
- Non vérifié : lecture des versions dans la vraie base Santé (le simulateur n'en a pas).

## 25 décembre 2026 — thèmes Menthe et Citron vert

- `AppPalette.Colors.wash` : couleur vive en haut de l'écran qui se fond dans le fond, dans les deux designs. C'est une image dessinée une fois (`LiquidBackdrop`).
- L'accent clair est volontairement foncé (olive, bleu pétrole) : le citron vif sur blanc est illisible. En sombre, l'accent est la couleur vive.

## 25 décembre 2026 — carte de guidage sur la montre

- `GuideMap.swift` : double tap sur l'écran pendant une séance en extérieur ; second double tap ou croix pour fermer. Couronne : zoom de 200 m à 2 km. Tracé limité aux 400 derniers points.
- La carte remplace les pages au lieu de les recouvrir, sinon la couronne changerait de page.
- Une annotation de `Map` ne reçoit pas l'environnement SwiftUI : le moteur est passé en paramètre à `HeadingArrow` (plantage sinon).
- La flèche utilise le cap du moteur, corrigé de la rotation de la carte. La rotation de la carte reste à vérifier sur la montre : le simulateur n'a pas de boussole.
- « Média » retiré des commandes, avec sa saisie manuelle. La détection automatique de la musique est conservée.

## 25 décembre 2026 — app montre : installation, plantage, synchronisation

- **Emplacement** : l'app montre est embarquée dans `Watch/` dès la compilation (`project.yml`), plus dans `PlugIns/`. `post-process-ios-app.py` n'est plus nécessaire.
- **Autonomie** : `WKRunsIndependentlyOfCompanionApp = true`. Installer l'iPhone d'abord, puis la montre.
- **Plantage en séance** : une fermeture donnée à une API Objective-C non annotée `Sendable` depuis une méthode `@MainActor` arrête l'app si elle est appelée sur un autre fil. Écrire `{ @Sendable … }` (`sendMessage`, `performChanges`, `ASWebAuthenticationSession`).
- **Synchronisation** : la montre envoie elle-même les séances sans accusé avec `transferFile` ; l'iPhone ouvre la liaison dès `init` et compare le manifeste à chaque ouverture. Le simulateur ne transporte pas ces fichiers : à vérifier sur les appareils.
- **Limite connue** : profils gratuits sans plateforme watchOS, valables 7 jours. L'installation depuis l'app Watch avait été refusée (« not trusted ») les 15 et 20 décembre ; non retestée avec le nouvel emplacement.
- Huit icônes ajoutées (`Brand/icones/14` à `21`).
- **Suppression** : « Supprimer la séance » (menu du détail) note l’identifiant et celui de la copie Santé dans `deleted-sessions.plist`, puis efface ; l’iPhone redemande l’effacement à la montre tant que son manifeste la contient. Depuis le 25/12 au soir, la copie dans Santé est effacée aussi.
- **Boussole du vent** : `TravelHeading` choisit entre déplacement GPS (au moins 0,7 m/s) et boussole, avec un délai de 3 à 4 s ; avant, la dérive du GPS à l’arrêt faisait sauter la flèche.
- **Barre du bas** : jamais masquée ; `folds_tab_bar()` la replie au défilement dans les pages de détail (iOS 26 et plus).
- **Suivi live (iPhone)** : carte en premier avec le tracé reçu, puis temps, distance et allure, allure moyenne, commandes, effort (cœur, zone, cadence, puissance). Vitesse, vitesse moyenne et pas retirés. Le chronomètre avance entre deux réceptions et s'arrête après 15 s sans nouvelle ; une coupure de plus de 30 s n'est pas reliée sur le tracé.

## 25 décembre 2026 — écritures excessives sur l'iPhone

Rapport iOS : 1 Go écrit en 5 h 45 (`diskwrites_resource`, build 3).

- **Cause principale** : `RouteShapeStore` limité à 2 000 tracés pour 3 902 activités. Chaque passage relisait et éjectait sans fin, avec une réécriture complète tous les 12 tracés. Limite portée à 50 000, écriture après une pause ou un quart de contenu nouveau.
- **Empreintes** (4 Mo) : réécrites en entier toutes les 10 séances. Les ajouts vont maintenant dans `session-digests.plist.journal`, réuni quand il a grossi.
- **Communes, versions système** : écrites par lots. **Récupération** : écrite seulement si elle change. **Météo** : la séance entière n'est plus réécrite pendant la passe de fond.
- **Open-Meteo** : cache réseau du système désactivé (`OpenMeteo.network`), chaque réponse est déjà rangée avec sa séance.
- Règle : un fichier réécrit en entier ne doit jamais l'être à chaque élément ajouté. `DiskWriteTests` le surveille.

## 25 décembre 2026 — dossier du projet et montre

- Projet déplacé dans `~/git/xcode/iWorkout` (version actuelle). Anciennes copies : `iWorkout-ancien`, `iWorkout-chatgpt`.
- L'app a quitté la montre entre 15:33 et 15:38 : suppression faite par l'utilisateur, pas un bug. Réinstallée à 15:40.

## 25 décembre 2026 — thème Encre et icônes

- Thème « Encre » (`AppPalette.encre`) : crème, bleu nuit, bleu pâle, lettres à empattements (`IWTheme.numbers`, `ThemeLettering`). Fond simple : lignes de relief en clair, quadrillage en sombre. Fond liquide : couloirs de piste.
- Icônes 22 à 25 fournies par l'utilisateur ; 26 « Encre » est un dessin original (`scripts/draw-ink-icon.py`). L'hirondelle et le nom Stridewell sont une marque : ne pas les reprendre.
- Catalogue commun `AppIcons.xcassets` pour l'iPhone et la montre.
- **Icône de la montre** : watchOS n'a pas de fonction pour la changer. L'iPhone note son choix dans `iWorkout/app-icon.txt` ; `scripts/watch-icon.sh` le lit et le passe à la compilation (`WATCH_ICON`). La montre change donc d'icône à l'installation suivante.

## 25 décembre 2026 — grand widget « Ma journée »

- `Widgets/Day` : anneaux, énergie (restante, départ, fatigue), distance, pas, pouls, stress estimé. L'extension lit Santé elle-même ; l'app lui transmet l'analyse par le dossier commun `group.fr.belmokhtar.iworkout` (`DayShare`, écrit seulement si le contenu change).
- Un nouveau matin est recalculé par le widget sans ouvrir l'app (`DayShare.energy`). iPhone verrouillé : dernière lecture du jour.
- `StressEstimate` : relevés SDNN comparés aux 30 jours précédents, hors séances et heure qui suit. Estimation propre à iWorkout, à toujours présenter comme telle.
- L'accès « Activité » (anneaux) est désormais demandé aussi sur l'iPhone.
- Vérification : `--demo-page widget` (données simulées) ; `--demo-index 1` pour le petit format et l'état vide.
- Nuit en cercle, sur un seul anneau dont la couleur change avec la phase (demande du 25/12) : `SleepNight` (phases et score estimé : durée 40, régularité 20, continuité 20, phases 10, récupération nocturne 10 ; critère non mesuré écarté, nuit courte plafonnée). Score au centre du cercle, sous l'icône lit. HealthKit ne donne pas le score de sommeil d'Apple ; ne jamais présenter le nôtre comme le sien.
- Anneaux vides : relevé sur l'iPhone le 25/12, la demande d'accès a déjà été traitée (`unnecessary`) mais Santé ne renvoie aucun résumé sur 7 jours, donc « Activité » est très probablement refusée. iOS ne permet pas de redemander : le widget ouvre `iworkout-action://rings`, qui explique où l'activer dans Santé. `--healthkit-diag` donne le détail (`rings`).
- Barre d'énergie : dégradé vif, de rose (vide) à turquoise (pleine).
- `devicectl … appGroupDataContainer` ne montre que `Library` : l'absence des fichiers JSON dans sa liste ne prouve rien.
- Météo (25/12) : carte d'accueil fine (température légère, rafales et direction à côté, min/max, pluie, lever et coucher du soleil, pollen et air). La première version, trop grossière, a été refusée : garder des textes petits et légers. Page détaillée validée (`WeatherPage`, données `WeatherOutlook` : 24 h, 7 jours, meilleur moment pour courir, propre à iWorkout).
- Open-Meteo donne parfois 0 % de pluie avec un code « pluie » : `isWet` retient l'un ou l'autre, et la quantité remplace alors la probabilité.
- Charge de la semaine : barres des 7 derniers jours et comparaison aux 7 précédents.
- Huit icônes en relief (27 à 34, noms en « 3D ») ajoutées à côté des versions plates ; `prepare-app-icons.py` recadre ces images sans cadre (`FULL`).

## 25 décembre 2026 — chaussures, vélos et périodes des statistiques

- Réglages > « Chaussures et vélos » : `Gear` et `GearLocker` (logique, testée), `GearStore` (`Gear-v1.plist`), `GearCenter` (kilométrage, notification), photos dans `GearPhotos` (deux au plus).
- **Affectation par défaut** : calculée à partir de périodes (`Gear.Rule`), rien n'est écrit par séance. Une seule paire par défaut et par sport ; la suivante ferme la période de la précédente, qui garde ses kilomètres. Un choix fait sur une séance l'emporte, chaussures et vélo séparément.
- Les chaussures saisies dans l'ancien journal sont reprises tant que `Gear-v1.plist` n'existe pas.
- Le fichier est lisible iPhone verrouillé, pour que la notification puisse partir quand la montre envoie la séance. Une activité d'une autre app n'est comptée qu'à l'ouverture d'iWorkout.
- Dans un formulaire, un interrupteur doit retirer le focus (`focus = nil`) : sinon iOS ressort le clavier sous le doigt.
- Statistiques : quatre périodes (`StatsPeriod`), 7 derniers jours, semaine depuis lundi, mois et année en cours. « Tout » retiré.

## 25 décembre 2026 — Encre unifié, source et souvenirs d'une séance

- Encre (à l'essai) : un seul rendu pour Simple et Liquid Glass, cartes blanc cassé `0xFFFCF6`. Trois jaunes plus foncés ont été refusés. Les deux anciens rendus restent derrière `triesInk` jusqu'à validation.
- Tendances : « À pied, toute la journée » en premier, puis les sports par temps passé ; la valeur lue s'efface quand le doigt se lève.
- Carte Source : modèle de la montre lu dans Santé à l'ouverture de la séance (`SystemVersions.watchName`), puis « Provenance ». Modèle inconnu : « Apple Watch ».
- « Souvenirs de la séance » (`SessionMemories`) est le dernier bloc de la fiche. Les tests d'écran (`reveal`) acceptent un élément en fin de page.

## 25 décembre 2026 — pièces de vélo et accessoires

- `Gear.Kind.accessory` : rattaché (`parent`) à un vélo ou à une paire, il compte leurs séances depuis sa date de début ; sans rattachement, il suit ses sports par défaut ou les séances cochées. Les accessoires se cumulent sur une séance.
- `Gear.limit` : km, heures, séances ou mois, pour tout l'équipement. Une limite en mois est programmée auprès d'iOS (10 h) et annulée à l'archivage ou à la suppression.
- « Remplacé ou entretenu » (`GearLocker.replace`) : note l'usage dans l'historique et repart de zéro.
- Les champs ajoutés à `Gear` sont facultatifs : un `Gear-v1.plist` plus ancien doit toujours se relire (`formerFile`).

## 25 décembre 2026 — sauvegarde et export des données

- Le journal, les séances corrigées et les parcours étaient exclus de la sauvegarde de l'iPhone. Ils y sont remis ; `DeviceBackup` retire aussi la marque des fichiers déjà écrits, à chaque ouverture. Seules les données recalculables restent exclues (`DigestStore`).
- Réglages > « Mes données » : archive ZIP (`DataExport`). Tout le dossier de données est copié, sauf une liste d'exclusions : un nouveau stockage est donc exporté d'office. Un fichier illisible arrête l'export. Les jetons Strava restent dans le trousseau.
- L'app ne sait pas encore relire cette archive.
- Sur Mac, retirer la marque d'un dossier échoue au hasard (Time Machine) : le test correspondant ne tourne que sur iOS.

## 25 décembre 2026 — tracé GPS dans Santé

- Les séances enregistrées par la montre n'avaient pas leur parcours dans Santé. `HealthRouteWriter` l'ajoute après l'enregistrement de la séance, jamais avant : un échec ne touche pas la séance.
- Un tracé non écrit reste dans `health-routes-pending` (réglages de la montre) et repart à l'ouverture suivante. Un tracé déjà présent n'est pas réécrit.
- Nouvelle autorisation d'écriture « Parcours d'exercice ». Les séances antérieures ne sont pas reprises (choix de l'utilisateur).
- Une séance « interrompue », sans exercice dans Santé, n'a pas de tracé dans Santé non plus.

## 26 décembre 2026 — garder l'app valable au-delà de 7 jours

- Un compte gratuit signe pour 7 jours, et iOS et watchOS le vérifient eux-mêmes : rien dans l'app ne peut l'allonger. `scripts/renew-signature.py` renouvelle donc avant la fin, depuis le Mac.
- Il reprend la dernière version installée (gardée dans `~/Library/Application Support/iWorkout-signature`), change les profils et réinstalle par-dessus, sans recompiler : un chantier en cours n'est jamais installé.
- **Toujours installer avec `deploy-devices.sh` ou `install-watch.sh`** : ils gardent la version pour le renouvellement. Après une installation faite autrement, le script refuse d'écraser et le signale.
- Il n'installe pas pendant une séance (`.in-progress.json` sur la montre), ni si la montre ne répond pas, ni si l'app a été retirée.
- Xcode réutilise un profil tant qu'il est valable : le script l'écarte pour en obtenir un neuf, et le remet en cas de refus.
- **Quota** : 10 identifiants par période de 7 jours pour tout le compte. iWorkout en prend 4, CookNote 2, Grab 2 ; les tests d'écran sur l'iPhone physique en prennent 2 de plus. Atteint le 26/12.
- CookNote et Grab sont renouvelées par le même script ; les installer avec `renew-signature.py install CookNote` (ou `Grab`).
- Commandes : `status`, `renew`, `install`, `enable` et `disable` (contrôle toutes les heures). Dans le Terminal, `renew` lance tout de suite les trois apps. Journal : `~/Library/Logs/iWorkout-signature.log`.

## 26 décembre 2026 — carte Sommeil

- Accueil : `SleepCard`, juste après « Énergie du jour ». Le détail (`SleepView`) couvre score, horaires, phases, réveils, FC, respiration, troubles respiratoires, VFC, SpO₂, température du poignet, dette et tendances, pour les 30 dernières nuits.
- La carte se limite à une barre plate des phases (`SleepBar`) et à six valeurs : couché, réveil, temps de sommeil, FC min, FC moyenne, score (choix de l'utilisateur). Tout le reste va dans le détail.
- `SleepCenter` lit Santé avec les mêmes fenêtres que le widget (21 jours de nuits, 30 de VFC) : le score doit rester identique des deux côtés. Les calculs sont dans `SleepFigures`.
- Widget « Ma journée » : l'anneau de la nuit ouvre `iworkout-action://sleep`. `HomeRouter` revient à la racine de l'accueil et place la carte en haut ; carte masquée : la page s'ouvre à la place.
- Nouvelles lectures dans Santé, iOS 18 et iPhone seulement : troubles respiratoires et signalements d'apnée. Pas sur la montre, où la demande s'ouvrirait au départ d'une séance.
- Corrigé : la SpO₂ était lue de 0 à 1 et affichée « 1 % ». `NightDetail.oxygenSamples` convertit aussi les nuits déjà enregistrées. Les minutes ont toujours deux chiffres.
- Grand widget (choix de l'utilisateur) : énergie en « restant/départ », sans la fatigue ; stress avec la même barre que l'énergie ; distance, pas et pouls en dernier ; tous les chiffres à la même taille, sauf le score de la nuit.
- Graphique 2D du sommeil sur le modèle de Santé (demande de l'utilisateur, capture à l'appui) : blocs pleins, enveloppe pâle continue, ni fond noir ni halo. La barre de l'accueil et l'anneau du widget restent nets : ne pas les fondre.

## 26 décembre 2026 — story et usure de l'équipement

- Story : modèle « Piste vide » (`StoryPlate10`, fourni par l'utilisateur), même piste que « Running blanc » sans le coureur. Les données se cochent par pastilles, juste sous les modèles.
- Usure (`Gear.wear`) : affichée sous la paire ou le vélo dans la fiche d'une séance ; un appui ouvre la fiche de l'équipement (usage sur limite, pourcentage, reste, moyenne par séance, séances restantes, date estimée). Le kilométrage de départ n'entre ni dans la moyenne ni dans le rythme.

## 26 décembre 2026 — revue de l'interface

Consignes et tableau des changements : `missions/revue-interface/PROMPT.md`.

- **Accueil** : carte « Mes outils » (Entraînements, Parcours, Journal, Équipement) ; choix de la période au-dessus des chiffres.
- **Activités** : menu « … » (comparer, fusionner, synchroniser), tirer pour actualiser, totaux par mois.
- **Fiche de séance** : blocs regroupés sous des titres ; la distance n'est plus répétée ; « Souvenirs » reste en dernier.
- **Statistiques et Tendances** : la charge et la physiologie ne figurent plus que dans Tendances.
- **Réglages** : zones et profil cardiaque sur leur propre page (`iOS/HeartProfileSettings.swift`).
- **Partout** : dates relatives (« Hier · 09:36 »), axes de durée en heures, libellés centrés sous les barres, silhouettes d'attente pendant la lecture de l'historique.
- **Montre** : historique en plus grand, source déplacée dans le détail.

À savoir : `scripts/run-host-tests.sh` échoue (« module 'iWorkoutShared' was not compiled for testing »), le script ne compile pas avec `-enable-testing`. Les mêmes tests passent sur simulateur.

## 27 décembre 2026 — ordre des écrans, calculs, fluidité

- **Accueil** : météo, énergie, sommeil, activités récentes, progression, condition physique, observations, niveau, charge, favoris, outils. `HomeLayout` version 3 : un ordre personnalisé est gardé. « Mes outils » est aussi en haut à droite.
- **Équipement** : retiré de l'accueil et du Journal. Il est dans Réglages, « Mes outils » et la fiche d'une séance.
- **Réglages** : montre et équipement, entraînement, puis le reste ; Tendances : synthèse, travail, résultat, terrain.
- **Calculs** : règles revues dans `PERFORMANCE.md`. `SessionAnalysis` passe en version 14, chaque séance est recalculée à sa première ouverture.
- **Installation en Release** (`deploy-devices.sh`, `install-watch.sh`, `renew-signature.py`) : code optimisé. Les écrans de démonstration n'existent qu'en Debug.
- **Accueil** : bandeau en direct, avancement et progression sont des vues séparées ; une mesure de la montre ne redessine plus toute la page.
- **Courbes** : identifiants stables (`DatedValue(date:value:)`). Ne pas créer d'`UUID()` dans un `body`.
- **Changement de thème** : la page des Réglages remontait tout en haut. Une branche `if` autour de la liste la recréait. Ne pas remettre de condition autour d'une `List` ou d'un `Form` selon le thème.

## 27 décembre 2026 (soir) : points info et page d'activité modulable

- **Point info sur les mesures.** 50 fiches ajoutées aux 33 existantes (`Shared/Models/MetricGuideBasics.swift`) : mesures de base, cœur, relief, nuit, stress, météo, air, équipement. Chaque fiche dit en clair ce que c'est, à quoi ça sert, comment c'est calculé et ses limites. Les textes suivent les règles du code : si un calcul change, sa fiche change aussi.
- `MetricGuide.titles` relie un libellé affiché à sa fiche. `DetailRow`, `OverviewRow`, `MetricCard`, `MetricRow`, `SectionCard` et `AthleteCard` montrent le « i » tout seuls ; un paramètre `guide` l'impose quand le libellé est ambigu.
- Cases du sommeil sur l'accueil et sur la montre : toute la case ouvre la fiche, un « i » à part serait trop petit. Aucun point info pendant une séance en direct ni dans les widgets.
- Fiche « Condition physique » corrigée : la tendance compare les trois dernières semaines à celles d'il y a cinq à neuf semaines.
- **Page d'une activité modulable** (`Shared/Models/SessionLayout.swift`) : 25 cartes à masquer, réafficher et déplacer, depuis le menu « … » ou le bas de la page. Un seul réglage pour toutes les activités, repris par l'image partagée et l'export des données. Les titres de rubrique ne s'affichent que dans l'ordre d'origine.
- L'en-tête d'un groupe de mesures est maintenant le bouton de sa page ; toucher le reste de la carte l'ouvre toujours.

## 28 décembre 2026 : rafraîchissement automatique, widget, icône et complication de la montre

- **Données à jour à l'ouverture.** `PhoneAppModel.start_sync` et `resume` relisent le sommeil et la récupération sans attendre la fin de la synchronisation. L'ancien délai de 20 minutes ne s'applique plus à l'ouverture.
- **Santé prévient l'app** (`iOS/HealthUpdates.swift`) : sommeil et séances dès leur arrivée, variabilité et pouls de repos au plus une fois par heure. Chaque arrivée recharge aussi le widget. Il faut « Actualiser en arrière-plan » : les Réglages d'iWorkout préviennent si l'option est désactivée.
- **Rythme du widget** (`Shared/Metrics/DayRefresh.swift`) : une demande par heure la nuit, toutes les 10 minutes de 5 h à 11 h tant que la nuit manque, sinon toutes les 20 minutes. iOS garde le dernier mot sur le moment exact.
- **Vibrations** : les courbes ne vibrent plus quand le doigt fait défiler la page. Elles vibrent encore quand on les parcourt.
- **Icône de la montre** (`scripts/watch-icon.sh`) : attend que l'iPhone réponde et retient le dernier choix dans `.deploy-icon`. watchOS fixe l'icône à l'installation : après un changement sur l'iPhone, il faut réinstaller.
- **Complication ronde « Ouvrir iWorkout »** (`Widgets/Kit/LauncherWidget.swift`) : l'icône choisie, copiée à la compilation, ou une silhouette sur un cadran teinté. Elle est dans l'extension existante, sans nouvel identifiant Apple.

## 29 décembre 2026 : Statistiques et Tendances réunies

État d'avant : commit `62b4196`. Un seul onglet « Statistiques », quatre thèmes (`StatsTheme` dans `iOS/StatsDashboardView.swift`, contenu dans `iOS/StatsThemes.swift`). Une carte n'existe que dans un seul thème.

- **Bilan** : synthèse, volume, allure et FC par course. C'est le seul thème soumis au choix de période, qui gagne « 12 mois » (`StatsPeriod.rolling`).
- **Forme** : condition physique, observations, charge, musculation.
- **Course** : endurance et efficacité, technique, terrain et météo, parcours habituels.
- **Records** : records, projections, sorties remarquables.
- Fusionnées : « Distance », « Durée » et « Volume de course » donnent une carte avec un choix Distance ou Durée ; « Niveau et seuils » rejoint « Condition physique », qui ouvrait déjà la même page.
- « Aller plus loin » montre les liens du thème, puis les explications et les outils.

## 29 décembre 2026 (après-midi) : FC tirées des mesures et page « Apparence »

- **FC de repos et maximale** (`Shared/Metrics/HeartProfile.swift`) : 60 et 190 étaient des valeurs par défaut. Le repos est la médiane des 28 derniers jours lus dans Santé (5 jours au moins). Le maximum est le battement le plus haut tenu 30 secondes au total dans une séance des deux dernières années ; un pic isolé de plus de 5 bpm est écarté.
- Si aucune séance n'approche 95 % de l'estimation par l'âge, la formule de Tanaka la remplace, et l'écran le dit. Sans mesure ni âge, la valeur en place est gardée.
- Un battement d'écart au repos est ignoré, pour ne pas recalculer la charge chaque matin. `AppSettings.manualHeartProfile` garde un réglage manuel.
- **Réglages > Apparence** : design, couleurs, luminosité, icône et mannequin sur une seule page.
- **Écrans de la montre** : `iOS/HeartZonesStrip.swift` et `iOS/RecentChart.swift` sont compilés dans les deux apps, donc l'aperçu des réglages montre le même dessin que la montre. Zones : la zone en cours ressort, chaque zone porte son temps, une barre compare les parts. Dénivelé et puissance : valeurs en haut, courbe dessous.

## 29 décembre 2026 (soir) : séries réglables sur la montre et page « Profil »

- **Séries** : répétitions et poids se règlent avant, pendant et après chaque série. `StrengthLog.planned` garde le réglage de la série en cours ou suivante ; sinon `WorkoutEngine.setTarget` propose la dernière série du muscle, puis la séance précédente. Pendant le repos, deux cartes : « En cours » (la série qui vient de finir, à corriger) et « Suivante ».
- **Réglages > Profil** (`iOS/ProfileSettings.swift`) : sexe, âge et mannequin ensemble. Le sexe et la date de naissance viennent de Santé ; sans eux, ils se choisissent dans l'app (`AppSettings.birthYear`). Le sexe lu remplace `trimpGender`, qui sert à la charge. L'autorisation du sexe n'est demandée que sur l'iPhone.
- **Carte Musique** : un `Label` dans un `LabeledContent` de formulaire étirait la ligne à 226 points.
- La montre de référence est la Series 7 (45 mm). Son simulateur n'existe pas sous watchOS 27.3 : écrans vérifiés en 40, 44 et 46 mm.
- **Réglages** : la VO₂ max n'y figure plus (elle reste sur la page de l'athlète) et les unités ont leur section.
- **Droit admin** (`iOS/AdminAccess.swift`) : « Corriger les séances pour les autres apps » n'apparaît que dans la version construite par `scripts/deploy-devices.sh`, qui passe `IW_ADMIN=YES`. Ne pas installer cette version sur le téléphone de quelqu'un d'autre.
- **Autorisations** (`iOS/AccessSettings.swift`) : la ligne Santé ouvre la page d'iWorkout dans les réglages d'iOS (`openSettingsURLString`), où l'on touche « Santé ». Le simulateur n'ouvre pas cette page : à regarder sur l'iPhone. Dans l'app Santé, l'adresse directe `AuthorizationManagement/<app>` existe, mais elle est réservée à cinq apps écrites en dur (vérifié sous iOS 27.3). L'état affiché porte sur l'écriture, iOS ne dit jamais si une lecture est permise.
- L'option « Masquer les séances supprimées de Santé » n'existe plus : elles sont toujours masquées, et leurs fichiers gardés.
- **Ordre des réglages** demandé : profil, Santé, zones et profil cardiaque, Strava ; puis la carte « Préférences » (unités, suivi sur l'écran verrouillé, apparence, app Musique).
- **Réglages sans icônes** : choisi sur maquette. Seul l'avertissement « Actualisation en arrière-plan désactivée » garde la sienne.
- **Type d'activité des séances programmées** : course en extérieur, tapis, marche ou musculation, à choisir dans « Composer ». Les fins d'étape et les cibles proposées suivent le type ; « Adapter les étapes » convertit celles qui ne conviennent plus. Une séance sans type enregistré reste une course. Sur la montre, « Séances guidées » existe pour chaque exercice et ne montre que les séances de ce type (une course va aussi sur tapis).
- **Préparer une séance de musculation** : « Mes outils » a deux entrées, course et musculation. En musculation, tout tient sur une page (choisi sur maquette) : le nom, les muscles à toucher (mannequin ou boutons), puis la liste des muscles, dont chacun s'ouvre sur place pour se régler ligne par ligne : répétitions × kilos × séries, avec le repos entre ces séries (`StrengthDraft.Line`). L'exercice enregistré garde une série par élément, avec son repos (`StrengthExercise.rest(after:)`), et la montre suit celui de chaque série. Le « + » entre deux lignes en ajoute une à cet endroit ; la poignée d'une ligne se glisse pour la déplacer avec son repos, ou se touche pour la monter, la descendre ou la supprimer. La fiche d'une séance préparée montre les exercices puis leurs chiffres, et « Programmer la séance » fait choisir la date et l'heure ; chaque date prévue s'annule sur place (agenda et montre), ou toutes en une fois. Le résumé d'un exercice réunit les séries identiques qui se suivent : « (50 × 20 kg) × 3 » (`StrengthTarget.lines`). Sans nom saisi, la séance prend celui de ses muscles. Seuls les exercices voisins d'un même muscle sont réunis (`StrengthGroup`), pour ne jamais changer l'ordre d'une séance enregistrée. Le favori se règle dans la liste des séances. Un modèle fourni se supprime (balayage ou fiche) et se rétablit depuis la liste (`Archive.hiddenTemplates`) ; « Exemple complet » (`TrainingProgram.strengthExample`) montre tous les réglages. Une case vide reprend la dernière valeur notée sur la montre. Sur la montre, la séance s'ouvre sur le premier exercice, propose chaque série avec ses valeurs, puis passe au suivant ; tout reste modifiable. « Prévu et réalisé » compare exercice par exercice. Les étapes (`blocks`) sont déduites des exercices, pour l'app Exercice et les anciennes lectures.
- **Boutons de balayage** (`SwipeButton`) : rouge pour supprimer ou retirer, bleu (accent) pour modifier, orange pour les favoris, vert pour dupliquer. Un modèle de séance se supprime sans confirmation ; les séances déjà programmées gardent leur copie.
- **Clavier** : glisser vers le bas le range sur toutes les pages (`KeyboardDrag`, dans `ContentView.swift`), même quand la fiche est déjà en haut ; faire défiler une liste le range aussi.
- **Langue** : demandée dans cette carte, pas encore faite. L'app n'a aucune traduction : environ 3 400 textes sont écrits en français dans le code.

## 29 décembre 2026 (nuit) : titres écoutés pendant la séance

- **Apple Music, iPhone ou montre** (`iOS/MediaHistory.swift`, `Shared/Metrics/MediaMatcher.swift`) : la bibliothèque Musique note la fin de chaque lecture, y compris celles de la montre. `PhoneAppModel.name_listens` remplace les sons sans titre par ces titres, à l'ouverture de l'app et à l'arrivée d'une séance. Les séances de moins de trois jours sont relues, les autres une fois. Vérifié sur les séances du 28 décembre : 13 titres retrouvés, iPhone hors de portée. Limites : seulement les titres présents dans la bibliothèque, et seulement leur dernière lecture.
- **Carte « Écouté pendant la séance »** : titres rangés sous leur app, artiste, heure, durée et FC ; six lignes, puis « Afficher les autres écoutes ». Un son sans titre coupé moins de 15 secondes ne fait qu'une ligne.
- **Spotify** (`iOS/SpotifyAccount.swift`) : connexion PKCE et 50 derniers titres, sans podcasts. Inactif tant que `SPOTIFY_CLIENT_ID` est vide dans `project.yml` ; jamais essayé sur un vrai compte. À confirmer alors : `played_at` est traité comme la fin du titre.
- **« Musique et allure » vers la séance** : chaque titre affiche la date de sa séance et l'ouvre (`MediaSessions`). Aucun écart quand le reste de la séance est plus de deux fois plus lent ou plus rapide : c'était surtout de l'arrêt.
- **Impossible aujourd'hui** : Podcasts (iOS liste les épisodes téléchargés, sans date ni position d'écoute), YouTube Music (aucune API d'historique), Deezer (création d'accès développeur fermée). Lire le lecteur d'une autre app exige un droit réservé par Apple ; les suggestions de Journal exigent un compte payant.
- `scripts/run-host-tests.sh` ne compile plus (module sans `-enable-testing`) : utiliser `swift test`.

## Langue (30 décembre 2026)

- Réglages > Préférences > Langue : Système (par défaut), Français, English, Español. `AppSettings.language` vaut nil pour Système ; une langue inconnue donne l'anglais.
- Le français écrit dans le code sert de clé : `tr("…")`, `tr(grouped:)` pour les milliers, `tr(stored:)` pour une valeur enregistrée en français. Traductions : `Shared/Localization/en.json` et `es.json`. Pluriel : `{1:séance/séances}`.
- Les valeurs enregistrées ou comparées (types d'activité, phases de sommeil) restent en français dans les données.
- `LocalizationTests` signale tout texte passé à `tr` sans traduction. Écrans de vérification : `--demo-language en`, `es` ou `system` (français par défaut).
- Les complications de la montre suivent la langue de la montre, pas ce réglage.

## Thèmes, mouvement et mannequin (30 décembre 2026)

- **Couleurs** : les palettes sont calculées par `scripts/palettes.py` (espace OKLCH), qui refuse un contraste inférieur à 4,5. Changer une couleur : modifier le script, puis recopier sa sortie dans `iOS/AppLook.swift`.
- **Quinze thèmes.** Six nouveaux ont deux lumières dans le fond (`isDuo`) : Crépuscule, Cerisier, Boréale, Dune, Or, Graphite (noir pur en sombre).
- **Règles d'écran** : titres de carte en couleur de texte, icône seule en couleur (`CardTitle`). La couleur vive est réservée à ce qui se touche ou se mesure. Pas de dégradé sur un contour de carte.
- **Mouvement** (`iOS/Motion.swift`) : ressorts communs, une seule arrivée par écran, rien avec « Réduire les animations » ni dans une image exportée. Aucune animation sans fin derrière une liste.
- **Régularité** (`iOS/RhythmStrip.swift`, `Shared/Metrics/ActivityRhythm.swift`) : semaine en cours et semaines d'affilée.
- **Mannequin** : une planche anatomique en gris, homme ou femme, avec un vrai visage et les fibres des muscles ; les muscles travaillés passent au rouge, sans masquer les fibres. C'est le style demandé par l'utilisateur, image à l'appui, après le refus de l'écorché, de la sculpture grise sans visage et du personnage dessiné en code. Les quatre illustrations sont originales (créées avec vidIQ) et se trouvent dans `iOS/Mannequin.xcassets`. `MannequinDrawing.swift` contient les contours des muscles relevés sur ces images : changer une image oblige à les relever de nouveau. `MannequinArt.swift` prépare le corps et chaque muscle une fois, puis affiche des images, sur l'iPhone comme sur la montre.
- **Montre** : `WorkoutPulse` porte les réactions de chaque seconde et `SessionReading` relit les valeurs de toute la séance à intervalle fixe : la page entière n'est plus recalculée chaque seconde.
- **Carte de la montre** : changer l'identité (`.id`) d'une `Map` à l'ouverture la faisait se redessiner sans fin et bloquait l'app. Déplacer la caméra par un lien (`MapCameraPosition`).
- **Carte plein écran** : le cap est isolé dans `MapHeading` ; tourner la carte ne reconstruit plus le tracé.
- **Tests** : fermer le clavier avant de toucher un interrupteur de formulaire, sinon le toucher tombe sur une touche.

## Demandes du 30 décembre, après-midi

- **Sommeil en deux phases** : la nuit du 30 affichait 6 h 19 au lieu des 8 h de Santé. Après plus de 45 min sans mesure, la nuit était coupée en deux et seule la plus longue moitié comptait. `episodes_from_segments` prolonge maintenant une nuit d'au moins 3 h de sommeil si l'on se rendort dans les 3 h, et un premier somme plus court dans les 90 min. Le temps levé (`Episode.breaks`) ne compte ni comme sommeil, ni comme temps au lit, et ses mesures cardiaques sont écartées. `formulaVersion` passe à 4 : les analyses gardées sont recalculées.
- **Carte météo** : celle de l'accueil et celle d'une séance s'ouvrent en touchant n'importe où (`AthleteCard.opensWhole`). Tant que la météo n'est pas lisible, seul le titre ouvre la page : la carte contient alors un bouton.
- **Écrans de musculation de la montre** : « Séries » et « Intensité et anneaux » se composent dans Réglages › Apple Watch › Musculation (trois données au plus, ordre, mannequin, anneaux, jauge). « Séries » se déplace et se masque comme les autres. Trois données nouvelles : séries faites, répétitions, poids soulevé. Un choix ancien garde « Séries » en premier.
- Vérification au simulateur montre : `--watch-strength heart,sets,volume --watch-strength-hide figure`.

## Vidéos 3D du parcours (30 décembre 2026)

- **Où** : séance › Options › Vidéo du parcours. Trois styles nouveaux, « Ville pop-up », « Mini-planète » et « Lumières de nuit », à côté de Plans et Satellite. Le dernier style choisi est gardé ; Plans par défaut.
- **Format** : 1080 × 1920, 30 images par seconde, durée choisie plus 3,5 s de vue finale (distance, temps, allure, FC moyenne). Environ 43 Mo pour 15 s.
- **Fichiers** : `Shared/Replay` (lecture des tuiles, découpage des polygones, déroulé du parcours) et `iOS/Replay` (tracé, décor, rendu, textes). L'écriture du fichier reste dans `iOS/SessionVideo.swift`.
- **Carte** : tuiles OpenFreeMap (données OpenStreetMap), 30 au plus, gardées en cache. Elles ne sont demandées qu'au choix d'un style 3D : la zone du parcours part alors chez OpenFreeMap, et l'écran le dit. La mention des sources dans la vidéo est obligatoire.
- **Shaders** : compilés au lancement du rendu depuis `ReplayShaders.swift`, car l'outil Metal d'Xcode n'est pas installé sur ce Mac. Une erreur dans ce texte n'apparaît donc qu'à l'exécution : lancer `VideoUITests`.
- **Limites** : sol plat, sans relief. Sur un très long parcours, la carte est moins détaillée et les bâtiments disparaissent.
- **Planète** : la face cachée se juge sur la sphère (shader), pas sur le triangle ; sinon de fines lignes sombres traversent le sol.

## Sommeil sans phase (30 décembre 2026, soir)

- Santé enregistre parfois un sommeil sans en donner la phase (`asleepUnspecified`, « non spécifié » dans le code), par exemple après s'être rendormi. Il était compté dans le total mais laissait un vide dans le graphe.
- Il est maintenant dessiné partout : page Sommeil, carte de l'accueil, cartes de séance et anneau du widget. Nom affiché : « Sans phase », en bleu-gris, à la hauteur du sommeil lent. `SleepNight.Stage.asleep` et `SleepStage.asleep`.
- Moins d'une minute : ignoré, car c'est un désaccord entre deux mesures. Le score ne change pas.
- **Deux sommeils séparés de moins de 2 heures** (demande de l'utilisateur) : un éveil orange les relie dans tous les graphes, et compte dans « Éveillé » et « Réveils » (`SleepRecoveryMath.bridged`). Le temps de sommeil et le score n'en tiennent pas compte autrement qu'avant. Un premier somme court rejoint aussi la nuit sous 2 heures. À partir de 2 heures, le trou reste visible. `formulaVersion` passe à 5.
- **Carte Sommeil de l'accueil** : toute la carte ouvre la page. La barre et les valeurs ne réagissent plus séparément.

## Cartes cliquables en entier (30 décembre 2026, soir)

- Toute carte qui résume une page l'ouvre, où qu'on la touche : accueil, Statistiques, fiches de séance (`opens_card` dans `DesignComponents.swift`). Le titre reste le bouton lu par VoiceOver.
- Les points info, sélecteurs, raccourcis et lignes gardent leur propre toucher.
- **Graphiques de ces cartes** : un toucher bref ouvre la page ; maintenir ou glisser lit la courbe. Sur les pages de détail, un toucher bref lit toujours la valeur.
- « Favoris » et « Activités récentes » ont maintenant un titre avec chevron. La carte « Progression » n'a pas de page : elle ne s'ouvre pas.
- Tests : `CardsUITests`.

## Onglet Outils, musique dans les statistiques (30 décembre 2026, soir)

- **Onglet « Outils »** au centre de la barre du bas (demande de l'utilisateur) : Accueil, Activités, Outils, Statistiques, Réglages. Cinq onglets est le maximum avant qu'iOS n'ajoute « Plus ».
- Le bouton en haut de l'accueil et le lien « Tous mes outils » des statistiques sont retirés : l'onglet les remplace. La carte de raccourcis « Mes outils » reste proposée dans « Personnaliser l'accueil ».
- **« Musique et allure »** quitte les outils : c'est une carte de Statistiques > Course (`MediaPaceCard`), avec les trois titres les plus rapides. La toucher ouvre la page complète.
- Vérification : nuit simulée d'il y a trois jours, `SleepUITests/testUnstagedSleep`.
