# Audit d’extension fonctionnelle — métriques et benchmark

Date de consultation des sources web : 24 décembre 2026. Document de conception en lecture seule. Il complète les rapports 01–09; l’état du code cité reste celui décrit dans ces rapports, à revalider avant implémentation.

## Synthèse

iWorkout possède déjà un noyau d’analyse plus riche que la simple fiche d’activité : séries FC/allure/puissance/cadence, splits, zones, records, qualité GPS, TRIMP, dérive, sommeil/récupération et météo sont calculés ou stockés selon les activités. Le principal levier n’est donc pas d’ajouter une multitude de scores opaques, mais de rendre les données complètes, traçables et comparables : import HealthKit des séries absentes, biomécanique, seuils personnalisés, charge longitudinale, analyses de parcours, et vues explicatives.

Limite d’audit : l’accès HealthKit est soumis aux autorisations par type, au producteur, au modèle/watchOS, à la période de conservation et à l’agrégation/coalescence. Un type documenté ne garantit pas une donnée présente. Lire « native » comme type HealthKit disponible, pas comme garantie qu’Apple Watch l’écrit pour chaque course.

## 1. Inventaire de l’existant

Les rapports [04-CATALOGUE-METRIQUES](04-CATALOGUE-METRIQUES.md) et [03-INVENTAIRE-FONCTIONNEL](03-INVENTAIRE-FONCTIONNEL.md) recensent l’implémentation. Synthèse des familles effectivement repérées :

| Famille | Mesures/séries | Exploitation et réserve |
|---|---|---|
| Activité | durée active/écoulée, distance, allure moyenne et lissée, vitesse, pause | Distance HealthKit fait foi; vitesse max plafonnée; vitesse live dérivée de l’allure. |
| FC | échantillons, moyenne/min/max/début/fin, zones, TRIMP, dérive/découplage | Zones peuvent être génériques; snapshot et réglages live peuvent diverger. |
| Course | puissance, cadence, longueur de pas, pas/foulées | Cadence déduite d’une longueur de pas quand disponible; plusieurs champs ont une qualité variable. |
| Route | GPS filtré, qualité, dénivelé/pentes, splits et records | Altitude GPS seule est bruitée; certains records peuvent différer selon la source de distance. |
| Physiologie | VO₂max HealthKit, sommeil, FC repos, HRV SDNN, récupération | VO₂max seulement la valeur Santé observée; récupération dépend du sommeil et de baselines. |
| Conditions | météo live/archives, vent relatif, batterie, connectivité | Météo archive chargée à l’ouverture; provenance et appariement temporel à montrer. |
| Historique | agrégats, records, régularité, comparaisons, séries | Réanalyse historique conditionnée par séries conservées; pas de reconstruction si données manquantes. |

Points à corriger/qualifier avant d’étendre : visibilité des métriques stockées (puissance/dynamique, provenance); distinction mesure/dérivation/estimation; cohérence distance pour records; précision et source altitude; qualité des données et trous; écrans qui ne consomment pas certains champs; vérifier série de FC à la pause et métadonnées d’unités. Champs déclarés morts/incomplets par l’audit interne : médias, métadonnées de séance, certains champs batterie téléphone/capteurs. Les données existantes doivent être vérifiées sur les vues et non présumées affichées.

## 2. Données HealthKit pertinentes

Types utiles à lire/importer en lecture seule avec consentement :

- Workout et événements : `HKWorkout`, segments, pauses, métadonnées, appareil/source; distance course/marche, énergie active, énergie au repos, pas.
- Running : `runningSpeed`, `runningPower`, `runningStrideLength`, `runningGroundContactTime`, `runningVerticalOscillation`; fréquence cardiaque, effort physique (MET), VO₂max/cardiorespiratory fitness.
- Santé longitudinale : HRV SDNN, fréquence cardiaque au repos, sommeil (catégories/stades selon sources), masse corporelle, énergie active, saturation en oxygène, fréquence respiratoire, température du poignet nocturne sur appareils compatibles, constantes vitales disponibles selon source.
- Marche/équilibre : vitesse/longueur de pas et asymétrie sont des types de marche; ce ne sont pas des mesures de dynamique de course et ne doivent pas être ré-étiquetés comme telles.
- Route : `HKWorkoutRoute` (coordonnées/altitudes/horodatage) et séries associées. Les permissions HealthKit et CoreLocation sont distinctes.

À importer en priorité : contact au sol, oscillation verticale, vitesse de course et effort physique si réellement attachés à la course; VO₂max et séries de récupération; poids avec date/source pour W/kg; respiration/sommeil comme contexte. Faire un inventaire de disponibilité par activité (coverage), conserver source, unité, timestamp et indicateur de qualité. Les échantillons peuvent être coalescés; les agrégats workout ne remplacent pas une série temporelle.

## 3. Catalogue qualifié des ajouts

Légende : D = directe; dér. = dérivée; est. = estimation; exp. = expérimentale. HK indique type natif. Complexité : B/M/H. Priorités P0/P1/P2/P3. Les sources concurrentes sont dans la matrice §4. La possibilité de recalcul s’entend seulement si les séries sources sont archivées/importables.

| Métrique, définition / intérêt | Type, unité et formule reproductible | Sources, HK, historique, capteur/API | Live / limites / visuel / coût / priorité |
|---|---|---|---|
| Temps actif et allure par segments; gestion d’effort | D/dér., s et min/km; durée active = somme des intervalles hors pause; allure = durée/distance | Workout + distance/pauses; HK oui; ancien recalcul via séries; GPS/Watch | Oui; les pauses automatiques doivent être cohérentes. Splits et courbe. B/P0. |
| Records par distance fixe (200 m à marathon), meilleur effort roulant | dér., s; interpolation sur distance cumulée monotone puis temps entre points; records qualifiés par précision/conditions | GPS ou distance/temps; HK partiel; historique si séries; aucun capteur extra | Partiellement; fenêtres glissantes sensibles au GPS, validation de couverture. Tableau records + courbes. M/P0. |
| Variabilité d’allure et temps dans zones d’allure | dér., s/%; seuils individualisés; durée d’intervalles dans chaque plage / durée active | allure, seuils; HK indirect; historique si séries | Oui; ne pas employer zones génériques; histogramme/séries. B/P0. |
| Grade-adjusted pace (GAP) | est., min/km; ajustement de coût énergétique selon pente, modèle publié (Minetti) puis calibration explicite; ne pas extrapoler pente extrême | GPS + altitude corrigée; HK route partiel; recalcul possible; DEM/API améliore | Non fiable à la seconde; pente GPS bruitée, modèle dépend surface/descente. Vue côte à côte/allure brute. H/P1. |
| FC de réserve, zones individualisées | dér., bpm/%; HRR=(FC−repos)/(max−repos); zones via bornes choisies/testées | FC + FC repos/max; HK FC et repos; historique partiel; test/capteur précision | Oui; FCmax estimée âge étiquetée estimation, zones ne sont pas diagnostics. Zones. B/P0. |
| Découplage cardio (efficacité aérobie) | dér., %; comparer rendement vitesse/FC ou puissance/FC entre blocs égaux, D=(rendement1−rendement2)/rendement1×100 | FC + allure ou puissance; HK; historique si série; aucun | Post-séance; seulement effort stable, terrain/température comparables. Deux panneaux. M/P1. |
| Puissance normalisée/variabilité et W/kg | dér.; W, W/kg; NP selon méthode documentée (moyenne mobile 30s au 4e puis moyenne puissance^4 racine quatrième), VI=NP/moyenne; W/kg=P/masse datée | Puissance, poids; HK runningPower + bodyMass; historique si séries; poids capteur/saisie | Oui (NP retardée); puissance Apple algorithme propriétaire, seuil/CP non déduit de façon certaine. Courbe et distribution. M/P1. |
| Contact au sol, oscillation verticale, longueur de foulée | D si HealthKit; ms, cm; stats robustes et tendances par allure/terrain | HK `runningGroundContactTime`, `runningVerticalOscillation`, `runningStrideLength`; historique si samples; Apple Watch compatible | Selon watchOS/source; mesures estimées par appareil et corrélées à la vitesse. Nuage vs allure et séries. M/P0. |
| Asymétrie course | pas native de course garantie; ne pas substituer l’asymétrie de marche; exp. capteur pied bilatéral | IMU/capteur externe; HK walking asymmetry hors course; historiques uniquement données instrumentées | Non sans capteur spécialisé; capteurs unilatéraux et définition variables. Aucune valeur par défaut. H/P3. |
| Dégradation intra-séance | dér.; pente de régression allure ou puissance vs temps/distance dans blocs à intensité comparable; dérive FC distincte | FC, vitesse, puissance; HK; séries historiques | Post-séance; pauses, dénivelé et intervalles confondent; montrer segmentation et incertitude. M/P1. |
| Charge par séance (TRIMP) | dér.; Banister = Σ Δt×HRR×0,64e^(1,92HRR) homme / 0,86e^(1,67HRR) femme (formule d’origine; profil déclaré requis) | FC, repos/max; HK; séries nécessaires | Non/live cumulable; choix sexe/formule limite l’exactitude individuelle. Courbe et paramètres. B/P1. |
| Charge de puissance/pace, CTL/ATL/TSB | dér.; TSS dépend seuil individuel; CTL/ATL EMA τ 42/7 j, TSB=CTL−ATL | historique complet + seuil; HK partiel; ancien recalcul seulement si sessions | Post-séance; TSB est balance de charge, pas readiness ni prédiction; signaler historique incomplet. PMC. H/P2. |
| RPE et charge session sRPE | déclaration + dér.; RPE 0–10; sRPE=durée min×RPE | entrée utilisateur; pas HK natif stable; historique si entré | Après séance; subjectif mais complète les signaux cardio. Questionnaire + charge. B/P1. |
| VO₂max/trend | D de HealthKit ou est. séparée; ml·kg⁻¹·min⁻¹; pas de formule universelle robuste sans protocole; afficher source Apple/valeur brute | HK VO₂max; ancien import possible si autorisé; test labo requis pour mesure de référence | Non; estimation wearable et facteurs confondants. Courbe avec provenance. B/P0. |
| Seuil lactique/ventilatoire et vitesse critique | est.; seuil via test validé ou modèle multi-efforts; CP/CS = paramètre d’ajustement d’efforts maximaux multi-durées, méthode publiée | puissance/allure + efforts/tests; pas HK fiable; historique si séries; lactate/ceinture pour validation | Non calcul fiable live; éviter de confondre seuils lactique/ventilatoire. Écran test, intervalle de confiance. H/P2. |
| Prédictions 5/10 km, semi, marathon | est.; modèle Riegel T2=T1×(D2/D1)^1.06, n’utiliser qu’en base; ajuster endurance par performances récentes validées | records récents, historique; aucun type HK; import séries | Non; extrapolation longue incertaine, parcours/météo/préparation ignorés. Fourchette, pas point unique. M/P2. |
| Sommeil, HRV et FC repos, tendances | D/agrégat; h, ms, bpm; moyennes/médianes nocturnes vs baseline personnelle robuste | HK sleep, SDNN, resting HR; anciennes valeurs si données disponibles | Non; HRV dépend posture, fenêtre, artefacts et méthode. Petits multiples, couverture. M/P1. |
| Réponse/récupération post-course | dér./exp.; récupération = séries HR/HRV/sommeil contextualisées vs baseline, pas score sans validation | HK; historique; aucun extra | Non; hydratation, maladie, alcool et stress confondent. Montrer observations séparées. H/P2. |
| Énergie et coût de course | D/est.; kcal HK; coût énergétique proxy = énergie/masse/distance, seulement mêmes sources et conditions | HK activeEnergy + poids; séries anciennes | Non; calories wearable sont estimées, économie dérivée très bruitée. Cartes avec provenance. M/P2. |
| Hydratation/sudation | exp.; aucune formule fiable depuis calories/météo seules; perte nette mesurée = masse avant−après + boissons−urine | pesée/boissons ou patch capteur; pas HK standard; données manuelles | Non; estimation météo seule ne doit pas produire volume prescriptif. Journal facultatif. H/P3. |
| Conditions météo et coût environnemental | D/est.; °C, humidité, vent, pression; rapprocher observations station au lieu/temps, vitesse relative vent = vecteur vitesse moins vent | WeatherKit/API + GPS; pas HK | Live météo accessible avec réseau; stations et microclimat incertains. Annoter la séance, ne pas “corriger” allure. M/P1. |
| Dénivelé, pente et coût de montée | dér.; m, %, VAM=m ascension/heure; altitude lissée/barométrique ou DEM, seuil anti-bruit documenté | route HK altitude/altimètre; DEM API externe optionnelle; historique GPS | Live cumulatif instable; descentes et ponts biaisent. Profil altimétrique avec qualité. M/P1. |
| Comparaison de parcours/répétitions | dér.; aligner par distance le long de route, comparer allure/FC/puissance sur segments et dispersion | GPS + séries; API carte optionnelle; historiques | Non; direction, météo, surface, GPS et sens doivent correspondre. Overlay cartes. H/P2. |
| Tendances et anomalies | dér./exp.; médianes glissantes, MAD/IQR et contrôle de couverture; alerte si mesure sort de baseline et données fiables | historiques multi-signaux; HK + séries | Post-séance; seuils descriptifs, ne pas diagnostiquer blessure. Série annotée. M/P1. |
| Plan structuré et coaching | programmation explicite par durée/distance/allure/FC/puissance; WorkoutKit steps/targets/schedule | WorkoutKit + objectifs utilisateur; historique et permission de sync | Watch oui pour guidance supportée; disponibilité API/targets version-dépendante. Pas de prescription médicale. H/P2. |
| Économie/efficacité multi-facteur | exp.; relation vitesse ou puissance, FC, pente, vent et température via modèle intra-individuel contrôlé | séries + météo + parcours + masse | Non; corrélation n’implique causalité, confusions fortes. Nuage stratifié, intervalle confiance. H/P3. |
| Batterie et continuité des données | D; % et lacunes par source/timestamp | Watch/iPhone et provenance; existant partiel | Oui; qualité opérationnelle, pas physiologie. Frise couverture. B/P1. |

### Données impossibles ou insuffisantes sans matériel/protocole

- Lactate sanguin, VO₂max mesuré en laboratoire, seuil ventilatoire réel : aucune lecture fiable des capteurs de montre seule.
- Déshydratation/sodium/perte sudorale individuelle : nécessite pesée/protocole ou capteur validé; météo n’est qu’un contexte.
- Cinématique 3D, force au sol, pronation, charge articulaire, risque individuel de blessure : GPS/IMU poignet ne suffisent pas.
- Asymétrie gauche/droite de course fiable avec une seule montre au poignet; asymétrie de marche HealthKit n’est pas équivalente.
- Glycémie, fatigue neuromusculaire, disponibilité énergétique et readiness clinique : non déductibles de manière fiable de FC/HRV/sommeil.
- Dénivelé exact rétrospectif lorsque la route/altitude n’a pas été conservée; qualité maximale GPS si seuls agrégats de workout subsistent.

## 4. Benchmark concurrentiel

Les sites et produits évoluent; la matrice indique les familles documentées publiquement, pas une équivalence d’algorithmes ni de tous les plans d’abonnement. « Oui » signifie présence de fonctionnalités comparables, pas accès à la formule propriétaire.

| Application | Analyse activité | Charge/forme | Récupération/sommeil | Course / prédictions | Parcours / social / plan |
|---|---|---|---|---|---|
| HealthFit | puissance, allure, FC, cadence, altitude, séries/exports | tendances et charge | métriques santé selon HealthKit | analyse multi-sport | export vers plateformes; pas coaching principal |
| Garmin Connect | dynamiques, puissance/FC, records | Training Status/load, fitness | sommeil, Body Battery selon appareil | VO₂max et prédictions selon appareil | plans/segments, appareil requis |
| COROS | puissance, allure, dynamique selon capteur | EvoLab Base Fitness, Load Impact, intensité | timer récupération | VO₂max estimé, prédictions et Running Fitness | plans et séances structurées |
| Polar Flow | FC, zones, Running Index | Cardio Load/Training Load Pro | Nightly Recharge/sommeil selon capteur | Running Index et prédictions | plans running, tests |
| Suunto | traces, allure, puissance selon appareil | TSS/effort selon appareil | ressources/récupération selon modèle | seuils/estimations selon appareil | cartes, itinéraires et plans partenaires |
| Strava | segments, GAP, zones, puissance/FC | Relative Effort, Fitness/Freshness | limitée; données externes | prédictions/insights variables, Athlete Intelligence | social, segments, routes, plans/abonnements |
| Runalyze | analyse détaillée, séries, records | TRIMP, monotonie/charge | intégration de données externes | effective VO₂max, prédictions | analyse historique et calendrier |
| TrainingPeaks | courbes, seuils, rTSS/hrTSS/TSS | CTL/ATL/TSB, PMC | récupération/insights selon offre | objectifs et planification | coaching et calendrier |
| Athlytic | métriques HealthKit et effort | exertion vs recovery | HRV, sommeil, recovery score | readiness / tendances, pas analyse course spécialisée | recommandations quotidiennes |
| Bevel | HealthKit, exertion | strain/training load | recovery, sleep, stress | synthèse fitness | recommandations et widgets |
| Stryd | puissance, zones, form power/dynamique avec pod | charge et zones puissance | limitée vs apps de santé | puissance critique et prédiction orientée puissance | workouts guidés; pod fortement utile |

### Différenciation crédible

Les concurrents exposent déjà la plupart des familles populaires. Opportunité iWorkout : provenance par point et niveau de confiance; couverture historique explicite; comparer le même parcours/segments à conditions mesurées; présenter allure, puissance et FC côte à côte sans les fusionner en note arbitraire; analyses hors ligne centrées Apple Watch; tests guidés et WorkoutKit; explication pédagogique des limites et des conditions de comparabilité.

## 5. Matrice de faisabilité technique

| Domaine | Sources actuelles | Extension nécessaire | Recalcul passé | Risque | Priorité |
|---|---|---|---|---|---|
| Séries HealthKit manquantes | lecteur workout et échantillons propres | import HKWorkoutRoute et types running dynamiques/effort, permissions, provenance/unité | Oui selon samples conservés dans HealthKit | Coalescence, permissions et plusieurs producteurs | P0 |
| Présentation/qualité | modèles et charts existants | couverture, source et badge direct/dérivé/estimé partout | Oui | UX plus dense | P0 |
| Biomécanique | longueur de pas/power | contact sol et oscillation, analyse conditionnée par allure | Oui si HealthKit accessible | disponibilité par appareil et variation algorithmique | P0 |
| Records/segments | distance, splits, GPS | un moteur unique de distance, fenêtres glissantes, filtrage qualité | Oui si séries | GPS à courte distance | P0 |
| Baselines physiologiques | recovery, HRV, sommeil | normalisation par individu, médiane robuste et minimum de couverture | Oui selon historique | données HealthKit fragmentaires | P1 |
| Charge longitudinale | TRIMP actuel | charge HR, puissance, RPE distinctes; EMA transparente | Oui si historique complet | modèle + trous + seuils | P1/P2 |
| Météo/topographie | météo et élévation partiels | météo archivée documentée, DEM/baromètre, alignement temps/lieu | Partiel | API, réseau, biais local | P1 |
| Prédiction | records/VO₂ observé | modèles publiés, validations rétrospectives, intervalles | Oui | extrapolation et biais de sélection | P2 |
| WorkoutKit | engine live | créateur de séances, sync avec consentement, cibles compatibles OS | Sans objet | compatibilité OS et UX de sync | P2 |
| Coaching/anomalies | historique interne | validation prospective et paramètres explicites | Oui | faux positifs, surinterprétation santé | P3 |

## 6. Roadmap proposée

1. **P0 — fiabiliser et exposer** : audit de couverture HealthKit par type/source; importer route et métriques de course natives; harmoniser unités et séries distance; afficher provenance et catégories de preuve; exposer splits, records et dynamique déjà calculés; avertir quand historique incomplet.
2. **P1 — analyses comparables** : zones individualisées; tendances FC/puissance/allure; dérive aérobie avec garde-fous; biomécanique par plages d’allure; météo et pente avec qualité; RPE optionnel; baselines sommeil/HRV descriptives.
3. **P2 — charge et préparation** : implémenter charges nommées séparément (Banister TRIMP, hrTSS/power-based seulement si seuil qualifié, sRPE), EMA/PMC avec couverture; tests de seuil guidés; prédiction de courses en fourchette; WorkoutKit.
4. **P3 — expérimental** : comparaisons de parcours assistées, détection de rupture de tendance, modèles de coût multi-facteur. Toute expérimentation doit être opt-in, explicitement non validée et évaluée avant généralisation.

## 7. Bibliographie sélective

### Apple
- [HealthKit documentation](https://developer.apple.com/documentation/healthkit)
- [WorkoutKit](https://developer.apple.com/documentation/workoutkit) — création, prévisualisation et synchronisation de séances planifiées.
- [Running power](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/runningpower)
- [Running ground contact time](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/runninggroundcontacttime)
- [Running vertical oscillation](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/runningverticaloscillation)
- [HKWorkout](https://developer.apple.com/documentation/healthkit/hkworkout)

### Applications
- [HealthFit — App Store description](https://apps.apple.com/us/app/healthfit/id1202650514)
- [Garmin Training Status](https://support.garmin.com/en-GB/?faq=VxKazDQ2mkAmDoQbJriEBA)
- [COROS EvoLab](https://support.coros.com/hc/en-us/articles/38180411247892-EvoLab), [Running Fitness Test](https://support.coros.com/hc/en-us/articles/36183438217364-Running-Fitness-Test)
- [Polar Running Index](https://support.polar.com/en/running-index), [Training Load](https://support.polar.com/au-en/support/the_what_and_how_of_training_load)
- Suunto : [site support et guides](https://www.suunto.com/Support/)
- Strava : [Relative Effort](https://support.strava.com/en-us/articles/15401794-what-is-relative-effort), [Fitness](https://support.strava.com/en-us/articles/15401765-fitness), [Athlete Intelligence](https://support.strava.com/en-us/articles/15401629-athlete-intelligence)
- Runalyze : [documentation](https://runalyze.com/help)
- TrainingPeaks : [TSS](https://help.trainingpeaks.com/hc/en-us/articles/204071744-TSS-Training-Stress-Score), [TSB](https://help.trainingpeaks.com/hc/en-us/articles/204071764-Form-TSB)
- Athlytic : [documentation](https://athlyticapp.com/)
- Bevel : [support](https://support.bevel.health/)
- Stryd : [knowledge center](https://support.stryd.com/)

### Méthodes scientifiques à consulter pour validation produit
- Banister EW et al., modèle TRIMP / training impulse (charge FC avec pondération exponentielle).
- Foster C et al., session-RPE comme méthode de quantification de charge.
- Minetti AE et al., coût énergétique de la course en fonction de la pente.
- Riegel PS, modèle de prédiction temps-distance; extrapolation limitée et à confronter à la littérature endurance récente.
- Seiler S, distribution d’intensité; éviter d’en tirer des zones universelles.
- Buchheit M, interprétation de HRV et réponses à l’entraînement; mesurer dans des conditions standardisées.

Ces références ne valident pas automatiquement l’usage d’un score clinique ou d’une recommandation individuelle. Avant lancement, documenter les protocoles, populations, biais et validations de chaque estimation.
