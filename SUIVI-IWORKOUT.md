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
- **Quota** : 10 identifiants par période de 7 jours pour tout le compte. iWorkout en prend 4, CookNote 2, Grape 2 ; les tests d'écran sur l'iPhone physique en prennent 2 de plus. Atteint le 26/12.
- CookNote et Grape sont renouvelées par le même script ; les installer avec `renew-signature.py install CookNote` (ou `Grape`).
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
