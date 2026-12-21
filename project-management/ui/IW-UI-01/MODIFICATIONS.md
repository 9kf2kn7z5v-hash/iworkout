# Modifications de la refonte (IW-UI-01)

Référence : commit `42ac7f3` (« Référence IW-UI-01 : état applicatif avant
refonte graphique iPhone »). Aucune donnée historique n'est modifiée ni
supprimée ; les services, calculateurs et le schéma de séance sont intacts.
Aucune modification de provisioning ; le déploiement Watch est suspendu par
le mandat (la refonte Watch est une mission ultérieure).

## 1. Nouveaux fichiers

| Fichier | Rôle |
|---|---|
| `iOS/IWTheme.swift` | Tokens charte centralisés (palette claire/sombre, métriques, zones, dimensions, typographies) + fond d'écran standard |
| `iOS/DesignComponents.swift` | SectionCard, MetricCard, UnavailableNote, DetailRow, RouteThumbnail (+ renderer UIKit en cache), HeartRateZoneBar, SplitRow, ChartStatChips |
| `iOS/HomeView.swift` | Écran Accueil : synthèse semaine, dernière course, progression 7 j / 28 j / annuelle, séances récentes, bandeau live |
| `iOS/ActivitiesView.swift` | Écran Activités : filtres temporels, groupement par mois, cartes compactes avec miniature de parcours, import Santé et comparaison conservés |
| `iOS/LiveSessionView.swift` | Suivi live restylé charte (extrait de l'ancien tab Course) ; mêmes commandes pause/reprise/arrêt envoyées à la montre |
| `iOS/StatsDashboardView.swift` | Statistiques : sélecteur de période (Semaine/Mois/Année/Tout), synthèse filtrée, barres distance/durée, tendances allure/FC, VO2max HealthKit, records, charge/régularité |
| `iOS/DemoSessionSeeding.swift` | Jeu de 5 séances déterministes (4 complètes multi-mois + 1 partielle interrompue) semé uniquement en mode vérification (`--demo-sessions seed`) ; jamais appelé au lancement normal |
| `Tests/iWorkoutUITests/ScreensUITests.swift` | Suite XCUITest de captures (7 écrans, voir TESTS.md) |

## 2. Fichiers réécrits ou re-stylés

| Fichier | Modification |
|---|---|
| `iOS/ContentView.swift` | Racine TabView 4 onglets charte (Accueil/Activités/Statistiques/Réglages), pile de navigation par onglet, accent charte, écran initial piloté par l'argument de vérification |
| `iOS/SessionDetailIOSView.swift` | Ordre imposé : en-tête → distance héro → carte 210 pt (Uni/Allure/FC) → résumé (temps/allure/FC/puissance/calories/dénivelé/cadence/pas/VO2max) → graphiques → analyse cardiaque/zones → splits → biomécanique → altimétrie → météo → sommeil/récupération → qualité des données → médias. Aucune information supprimée ; états indisponibles compacts |
| `iOS/SessionAnalysisSections.swift` | Les 6 sections d'analyse re-stylées charte (SectionCard/DetailRow/HeartRateZoneBar/SplitRow/UnavailableNote) ; toute la logique calculée est conservée à l'identique |
| `iOS/SynchronizedChartsView.swift` | Couleurs sémantiques par métrique, chips min/moyenne/max, style de courbe commun factorisé, curseur synchronisé conservé |
| `iOS/SettingsView.swift` | Form natif en 6 groupes : Préférences (unités), Zones cardiaques (recalcul depuis l'âge Santé + 5 bornes réglables), Paramètres d'entraînement (FC repos/FC max/sexes pour TRIMP), Santé et autorisations (état HealthKit, âge, VO2max, demande d'accès), Synchronisation (lignes descriptives factuelles — pas d'API de statut public), Informations application (version/build/schéma) |
| `iOS/HealthWorkoutDetailIOSView.swift` | Re-stylé charte : cartes SectionCard, cellules métriques cliquables, graphiques colorés par métrique, états indisponibles |
| `iOS/SessionComparisonView.swift` | Grilles métriques et splits re-stylées charte, avertissement de distances différentes conservé |

## 3. Fichiers supprimés

| Fichier | Motif |
|---|---|
| `iOS/RunTabView.swift` | Remplacé par LiveSessionView (suivi) + Réglages (réglages rapides) |
| `iOS/HistoryListView.swift` | Remplacé par ActivitiesView |
| `iOS/StatsView.swift` | Remplacé par StatsDashboardView |

## 4. Fichiers d'infrastructure (mode vérification)

| Fichier | Modification |
|---|---|
| `iOS/LaunchArguments.swift` | Arguments `--demo-screen <home|activities|detail|stats|settings|live>`, `--demo-sessions seed`, `--demo-appearance <light|dark>` ; aucun effet sans ces arguments |
| `iOS/PhoneAppModel.swift` | Appel du semis de vérification à l'initialisation (uniquement si argument présent) + instantané live factice pour l'écran de suivi (uniquement `--demo-screen live`) |
| `iOS/iWorkoutApp.swift` | Apparence forcée en mode vérification + branchement de l'instantané live factice ; la synchro est ignorée en mode vérification pour des captures déterministes |
| `project.yml` / `iWorkout.xcodeproj` | Ajout de la cible de tests UI `iWorkoutUITests` (XcodeGen) |

## 5. Décisions techniques notables

- **Miniatures de parcours** : tracé dessiné sur un contexte de rendu UIKit
  (déterministe, hors ligne, mis en cache, fond suivant l'apparence) plutôt
  qu'une carte interactive par cellule de liste.
- **Captures AVANT/APRÈS** : les AVANT proviennent d'un worktree détaché sur
  `42ac7f3` (UI d'origine intacte, seule l'infrastructure de vérification
  ajoutée) ; les APRÈS sur la branche courante. Même jeu de données des deux
  côtés.
- **Apparence des captures** : forcée par argument de lancement car le
  simulateur headless ne suit pas le réglage système ; en production l'app
  suit le système.
- **Synchronisation (groupes Réglages)** : aucune API de statut public sur le
  coordinateur de synchro → lignes descriptives factuelles du mécanisme,
  aucune donnée d'état inventée.
- **Mode vérification strictement opt-in** : sans les arguments de lancement,
  aucun semis, aucun instantané factice, aucune apparence forcée ; le
  comportement de production est inchangé.

## 6. Périmètre respecté

- Swift 6 strict, iOS 17 minimum, aucune bibliothèque externe.
- Services et calculateurs existants réutilisés tels quels (aucune logique
  métier modifiée).
- Données historiques préservées (mêmes séances, même magasin).
- Jamais de données de démo en production (semis conditionné à l'argument).
- Provisionning et déploiement Watch inchangés et suspendus.
