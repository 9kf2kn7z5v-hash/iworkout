# iWorkout

Application de course à pied native pour **Apple Watch** (enregistrement) et **iPhone** (consultation), inspirée du style visuel de l'app Workout d'Apple. Swift 6 strict, SwiftUI, sans backend, sans faux : chaque valeur affichée provient d'un capteur, d'HealthKit ou d'un calcul documenté.

## Fonctionnalités

**Apple Watch (extension)**
- Enregistrement de séances via `HKWorkoutSession` / `HKLiveWorkoutBuilder` (course).
- Écran live : chrono, distance, allure (lissée), fréquence cardiaque colorée par zone, puissance, cadence, carte du parcours en direct (`MapPolyline`).
- Boussole : cap du coureur (CoreMotion) avec indicateur d'incertitude quand les mesures sont anciennes ou instables.
- Vent : flèche de direction de **déplacement** du vent (provenance + 180°), vitesse et ancienneté de l'observation météo.
- Météo WeatherKit rafraîchie pendant la séance ; une observation n'est **jamais présentée comme actuelle** au-delà de 15 minutes (son ancienneté est affichée).
- Pause / reprise / arrêt ; récupération d'une séance interrompue (snapshot persisté).
- Historique des 20 dernières séances sur la montre (règle de capacité), détail complet de chaque séance.

**iPhone (compagnon)**
- Historique complet des séances synchronisées, détail : statistiques, parcours sur carte, graphiques (fréquence cardiaque, allure), répartition par zones, météo, qualité GPS.
- Statistiques globales : distances, temps, allure globale, plus longue séance, calories, **VO2max HealthKit réel** (ou « Non disponible » — jamais inventé).
- Réglages des 5 zones cardiaques : l'iPhone est la **source de vérité**, les bornes sont poussées vers la montre à chaque modification.

## Architecture

```
iWorkout.xcodeproj        (généré par XcodeGen depuis project.yml, versionné)
├── Shared/               Module partagé (framework iWorkoutShared, iOS + watchOS)
│   ├── Models/           RunningSession, AppSettings, LiveMetrics, zones, météo, GPS…
│   ├── Metrics/          Calculs purs : allures, cadence, zones, stats, math GPS/vent
│   ├── Formats/          Formateurs partagés (virgule française explicite)
│   ├── GPS/              Filtre de points GPS, qualité du signal (purs, testés)
│   ├── Location/         CLLocationManager (fitness, fond d'écran)
│   ├── Compass/          CMMotionManager + suivi de cap lissé (pure logic testable)
│   ├── Weather/          WeatherKit + règles de présentation (vétusté)
│   ├── Store/            Stockage JSON fichier par séance (écriture atomique)
│   ├── Sync/             Protocole WatchConnectivity (enveloppes, morçelage, conflits)
│   └── Engine/           Machine à états de séance, service HealthKit, WorkoutEngine
├── Watch/                App watchOS (conteneur) + extension (toute l'interface)
├── iOS/                  App compagnon (historique, stats, réglages, VO2max)
├── Tests/iWorkoutSharedTests/   Tests Swift Testing (hôte + simulateur iOS)
└── scripts/              compile-check.sh (swiftc multiplateforme), run-host-tests.sh
```

- **Couches** : vues SwiftUI → moteur `@Observable` (`WorkoutEngine`, `PhoneAppModel`) → services injectables (`LocationService`, `CompassService`, `WatchWeatherService`, `SyncCoordinator`, `SessionStore`) → logique pure testable.
- **Persistance** : un fichier JSON par séance (`schemaVersion`, écriture atomique). Choisi plutôt que SwiftData pour un contrôle total de l'idempotence de la synchronisation et un comportement identique montre/iPhone.
- **Concurrence** : Swift 6 strict ; la logique de séance est isolée de l'interface et pilotable par des horodatages injectés.

## Décisions et règles documentées

| Sujet | Règle |
|---|---|
| **Distance** | Source de vérité : distance cumulée HealthKit (`distanceWalkingRunning`). Le tracé GPS alimente la carte et le rapport de qualité, pas la statistique de distance. |
| **Filtre GPS** | Rejet si `horizontalAccuracy > maxGPSErrorMeters` (30 m), dédoublonnage < 0,5 s, saut rejeté si déplacement > vitesse plausible (12 m/s) × intervalle × facteur (2,0). Les points rejetés ne déplaçant jamais la référence ; coupures > 5 s comptabilisées. |
| **Allure** | Lissée sur fenêtre glissante (30 s, distance minimale 20 m dans la fenêtre). |
| **Temps actif** | Exclut les pauses (segments actifs recalculés à chaque pause/reprise). |
| **Cadence** | Calculée depuis `runningStrideLength` + distance (pas de type natif « cadence course » dans HealthKit) : pas = distance / longueur de pas. |
| **VO2max** | Uniquement la dernière mesure réelle HealthKit (L/min/kg) ; sinon « Non disponible ». Jamais estimé. |
| **Météo** | Rafraîchie toutes les `weatherRefreshMinutes` (12 min) pendant la séance, uniquement si position GPS connue. Âge maximal « actuelle » : 15 min ; au-delà, l'ancienneté est affichée. |
| **Vent** | Flèche = direction de **déplacement** du vent = provenance météorologique + 180° (`travel_direction`). |
| **Boussole** | Cap horaire = −yaw (référence nord magnétique, `.xMagneticNorthZVertical`), lissage exponentiel circulaire (α = 0,4). Incertain si dernière mesure > 3 s ou dispersion circulaire > 45° sur 6 s (anneau pointillé + « ≈ »). |
| **Commandes multimédia** | Mécanisme natif uniquement : watchOS n'expose aucune API pour intercepter le geste système ni lire le Now Playing d'autres apps ; rien n'est simulé, la lecture reste sous le contrôle du système. |
| **Synchronisation** | Idempotente par UUID. La montre publie un manifeste (UUID + révision) ; le téléphone demande les séances absentes ou dont la révision locale est plus ancienne ; envoi en fragments base64 < 500 Ko ; accusé après persistance. Conflit : la plus haute révision gagne, à révision égale la date de fin la plus récente, sinon la locale. Aucune duplication possible. |
| **Historique montre** | 20 séances conservées sur la montre (trim à la finalisation et à la récupération) ; l'iPhone conserve tout. |
| **Zones cardiaques** | 5 zones à bornes saisies (pas de formule imposée), source de vérité iPhone, poussées vers la montre à chaque activation et à chaque modification. |

## Prérequis et build

- Xcode 27 (Swift 6, SDK iOS 27 / watchOS 26), cibles minimales **iOS 17 / watchOS 10** (Apple Watch Series 7 et plus).
- Ouvrir `iWorkout.xcodeproj`. Schemes : `iWorkout` (iPhone + framework iOS) et `iWorkout-Watch` (watchOS).
- Régénérer le projet si besoin : `xcodegen generate` (la spec est `project.yml`).

Autorisations demandées (justifiées dans les Info.plist) : santé (lecture cardio/calories/distance/puissance/longueur de pas/VO2max, écriture workout), localisation always-and-when-in-use (tracé en arrière-plan), mouvement (boussole).

## Tests

- `./scripts/run-host-tests.sh` : exécution des tests Swift Testing sur l'hôte macOS (logique pure : modèles, métriques, formats, store, sync, GPS, machine à états, boussole, météo, stats globales).
- Dans Xcode : même suite sur le simulateur iOS (scheme `iWorkout`, ⌘U), plus la couverture compilation de l'app iOS et de l'extension watch.
- `./scripts/compile-check.sh` : vérification de compilation complète sans xcodebuild (framework iOS 17 + watchOS 10, app iOS, extension watch, Swift 6 strict).

## Confidentialité

Aucun serveur, aucun compte : les données restent sur l'appareil et passent de la montre à l'iPhone via WatchConnectivity. Les autorisations limitent la lecture aux types réellement affichés.
