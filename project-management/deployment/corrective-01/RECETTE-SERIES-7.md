# Recette IW-01-C01 — Autonomie Apple Watch Series 7 (iPhone éteint)

Procédure de validation physique du complément C01 (autonomie, historique,
écran live). À exécuter sur **Apple Watch Series 7** avec l'**iPhone éteint**
et les connexions réseau de la montre désactivées.

## Prérequis

- Build déployé sur la montre : `./scripts/deploy-devices.sh install` (contournement
  de l'installation depuis l'app Watch, limitation équipe gratuite documentée).
- Sur la montre : Réglages → Wi-Fi → **désactivé** (Series 7 : pas de cellulaire).
- iPhone : **éteint** (pas seulement en veille).
- Santé sur la montre autorisée (demande au premier démarrage d'une séance ;
  l'historique demande la lecture des activités au premier affichage).
- Avant la recette : au moins quelques courses présentes dans Santé
  (issues de n'importe quelle application, y compris l'app native de la montre)
  afin de vérifier la règle des 20 et le dédoublonnage.

## Étapes

### 1. Historique hors ligne (avant toute séance)

1. Ouvrir iWorkout sur la montre → onglet **Historique**.
2. Vérifier :
   - Les 20 courses à pied les plus récentes, **toutes applications confondues**
     (badge source par entrée : « iWorkout », « Apple Watch », autres apps).
   - Tri par date décroissante.
   - Mention **« Actualisé le … »** en tête de liste (« · cache » si la requête
     HealthKit a échoué — attendu possible avec l'iPhone éteint : le cache
     persistant doit rester consultable).
   - Aucun doublon entre une séance iWorkout locale et sa copie Santé.
3. Bouton d'actualisation (flèche) : l'historique ne doit jamais devenir illisible
   en cas d'échec (repli sur le cache).

**Critère :** consultation complète des 20 dernières courses disponibles, sans
iPhone, sans Wi-Fi.

### 2. Démarrage de séance + écran live automatique

1. Onglet **Course** → **Démarrer**.
2. Autoriser la localisation et Santé si demandé.
3. Dès confirmation du démarrage (HealthKit), l'écran live s'affiche
   **automatiquement en plein écran** — aucun bouton intermédiaire
   « Séance en cours » (défaut corrigé).
4. Vérifier les 4 pages (glissement latéral, points de pagination) :
   - **Page 1 Course** : chrono grands caractères qui avance, distance cumulée,
     allure lissée, cardio coloré selon la zone, allure moyenne.
   - **Page 2 Performance** : puissance, cadence, calories actives, dénivelé
     (« — » tant que non mesuré est correct).
   - **Page 3 Navigation** : carte + tracé GPS qui s'allonge, boussole avec
     indicateur de fiabilité (cercle pointillé + « ≈ » si cap incertain),
     vent/météo si disponibles, sinon mention « Météo — » ; avec Wi-Fi coupé,
     le fond de carte peut être absent : le **tracé local reste visible** et la
     mention « Sans réseau : tracé local sans fond de carte » s'affiche.
   - **Page 4 Commandes** : Pause / Reprendre / Arrêter (avec confirmation
     « Arrêter la séance ? » avant tout arrêt).
5. Aucune valeur inventée : « — » quand une donnée est indisponible ;
   les métriques évoluent aux fréquences réelles des capteurs (pas d'affichage
   artificiellement fluide).

**Critère :** écran live automatique, métriques réelles acquises sur la montre
seule, aucune interruption liée au réseau/météo/fond de carte.

### 3. Enregistrement pendant la mise en veille de l'écran

1. Quitter l'app (digital crown) sans arrêter la séance ; laisser l'écran se verrouiller.
2. Courir (ou marcher rapidement) 3–5 minutes.
3. Rouvrir l'app : **l'écran live réapparaît automatiquement** avec le chrono,
   la distance et le tracé à jour.
4. Vérifier que la distance progresse pendant la veille (GPS en mode workout,
   `UIBackgroundModes: location`).

**Critère :** enregistrement continu écran verrouillé ; retour sur l'écran live
à la réouverture si la séance est active.

### 4. Pause, reprise, arrêt

1. Page 4 → **Pause** : chrono actif figé, indicateur pause visible page 1.
2. **Reprendre** : le chrono reprend.
3. **Arrêter** → confirmer (« Confirmer ») : résumé de fin (distance, durée,
   allure), puis « Retour » ramène à l'accueil.

**Critère :** pause/reprise/arrêt fonctionnels ; arrêt impossible sans confirmation.

### 5. Sauvegarde locale + absence de perte

1. Avec l'iPhone toujours éteint, redémarrer l'app : la séance terminée figure
   en tête de l'historique (persistance locale).
2. (Optionnel, preuve disque) récupérer le conteneur de la montre et vérifier
   le fichier de séance JSON dans Application Support/iWorkout/sessions/.

**Critère :** séance conservée localement sans téléphone ; aucune suppression
de séance non synchronisée (même au-delà de 20 séances locales).

### 6. Synchronisation après reconnexion

1. Rallumer l'iPhone, le déverrouiller, attendre le lien Watch–iPhone.
2. Ouvrir l'app iPhone : la séance de la montre apparaît dans l'historique
   (manifeste republié à l'activation du lien).
3. App Santé (iPhone) : le HKWorkout de la séance est présent.
4. Sur la montre, l'historique s'actualise (mention « Actualisé le … » à jour)
   et la séance iWorkout n'apparaît qu'**une fois** (dédoublonnage par UUID
   HealthKit enregistré à la finalisation).
5. Répéter l'étape 6 avec une seconde séance : **absence de perte ou de
   duplication** (compter les entrées avant/après sur iPhone et montre).

**Critère :** synchronisation différée complète au retour du téléphone, sans
perte ni doublon.

## Consignes de capture (preuves)

- Captures d'écran montre : historique (avec mention d'actualisation), page 1,
  page 3 (tracé hors réseau), résumé de fin, historique post-synchronisation.
- Journaux si anomalie : `xcrun devicectl device info details --device <UDID>`
  puis récupération des crash reports du conteneur montre (procédure existante
  de la mission, cf. captures de la phase 3).
- Consigner les résultats (OK / KO + description) dans
  `project-management/deployment/corrective-01/VALIDATION-PHYSIQUE.md`
  et cocher la checklist `missions/iw-01-c01/checklist.md` §8–§11.

## Limitations attendues (documentées, non bloquantes)

- Installation depuis l'app Watch bloquée à 99 % (équipe gratuite) →
  déploiement par `scripts/deploy-devices.sh install`.
- Livraison HealthKit en arrière-plan (HKObserverQuery) indisponible sans
  compte payant : l'historique s'actualise au lancement, au retour au premier
  plan, après une séance et à l'activation du lien — pas en arrière-plan pur.
- Météo live indisponible (WeatherKit, compte payant) : page 3 affiche
  « Météo — » ; jamais de blocage de l'enregistrement.
