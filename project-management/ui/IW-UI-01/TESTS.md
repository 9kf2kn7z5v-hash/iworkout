# Tests et vérifications (IW-UI-01)

## 1. Tests hôte (logique métier partagée)

Commande : `bash scripts/run-host-tests.sh`

Résultat final : **259 tests / 50 suites — tous verts** (exécutés après les
dernières modifications de la refonte). Aucune régression fonctionnelle :
splits, zones cardiaques, statistiques agrégées, trim de l'historique,
séries dérivées du tracé GPS, serialisation, enveloppe de synchronisation,
présentation du détail unifié…

## 2. Suite XCUITest de captures (`iWorkoutUITests`)

Fichier : `Tests/iWorkoutUITests/ScreensUITests.swift` (cible ajoutée dans
`project.yml`). Chaque test lance l'app en mode vérification
(`--demo-screen <écran>` + `--demo-sessions seed`), atteint l'écran sans
intervention manuelle et sauvegarde des PNG dans le conteneur de l'app
(`<conteneur>/tmp/iw-ui01-shots/`), récupérables sur l'hôte.

| Test | Écran | Captures |
|---|---|---|
| `test_01_home` | Accueil (onglet actif par défaut) | `home` |
| `test_02_history` | Activités (onglet tapé) | `history` |
| `test_03_detail_full` | Détail de la séance complète (ouverture automatique en mode `detail`) | `detail_top`, `detail_mid`, `detail_bottom` (défilements) |
| `test_04_detail_partial` | Détail de la séance partielle (2ᵉ carte tapée) | `detail_partial` |
| `test_05_stats` | Statistiques (période par défaut, puis bouton « Tout ») | `stats`, `stats_all` |
| `test_06_settings` | Réglages | `settings` |
| `test_07_live` | Bandeau live sur l'accueil puis écran de suivi (instantané factice en mode `live`) | `home_live`, `live_screen` |

Commande :

```
xcodebuild test -project iWorkout.xcodeproj -scheme iWorkout \
  -destination "platform=iOS Simulator,name=iPhone 17" \
  -derivedDataPath .deploy-derived -only-testing:iWorkoutUITests
```

Résultat final : **7/7 tests verts, en mode clair comme en mode sombre**,
avec les 11 captures produites à chaque passe.

### Apparence pilotée

Le simulateur headless ne suit pas le réglage système d'apparence ; la suite
lit un fichier pilote (`/tmp/iw-ui01-appearance` contenant `light` ou `dark`)
et transmet `--demo-appearance` au lancement. En usage normal (sans ces
fichiers ni arguments), aucune apparence n'est forcée.

### Déterminisme

- Jeu de 5 séances semé avec un semis déterministe (mêmes valeurs à chaque
  lancement) ; synchro ignorée en mode vérification.
- Carte du parcours du détail non interactive en mode vérification
  (les glissements de test font défiler la page au lieu de panoramique la
  carte) ; en production elle reste pleinement interactive.
- Identifiants d'accessibilité posés sur les liens de navigation
  (`live-banner`, `activity-card`) pour des sélections stables.

## 3. Captures AVANT / APRÈS

Dossier : `project-management/ui/IW-UI-01/screenshots/`

| Jeu | Mode clair | Mode sombre | Provenance |
|---|---|---|---|
| `before/` | 9 captures | 9 captures | worktree détaché sur `42ac7f3` (UI d'origine intacte + infrastructure de vérification seulement) |
| `after/` | 11 captures | 11 captures | branche courante (refonte) |

Même jeu de données des deux côtés. Les 2 captures supplémentaires « after »
(`live_screen`, `stats_all`) correspondent à des écrans/états nouveaux
créés par la refonte.

Les données des captures sont synthétiques (séances semées) ; le tracé est
une boucle générique déterministe. Aucune donnée réelle d'utilisateur.

## 4. Contrôle visuel effectué

Chaque capture « after » a été inspectée manuellement (clair + sombre) :

- Accueil : synthèse semaine (distance héro, courses, temps actif, barres 7 j),
  dernière course avec miniature, progression, séances récentes, bandeau live.
- Activités : titre, filtres, groupement par mois, cartes compactes,
  miniature du parcours réel, pastille d'interruption sur la séance coupée.
- Détail complet : distance héro, carte 210 pt, résumé complet, graphiques
  colorés par métrique avec chips min/moyenne/max, zones, splits, altimétrie,
  météo, sommeil, qualité des données.
- Détail partiel : états indisponibles compacts, aucune valeur inventée.
- Statistiques : sélecteur de période, VO2max (état honnête « non disponible »),
  synthèse filtrée par période.
- Réglages : 6 groupes, steppers de zones, recalcul âge Santé.
- Live : bandeau + écran de suivi (métriques héro, grille secondaire,
  commandes pause/arrêt, carte).
- Miniatures de parcours conformes aux deux apparence (fond clair/sombre).

## 5. Limites

- Le VO2max et les données de récupération dépendent de HealthKit : sur
  simulateur sans autorisations, les états « non disponible » sont affichés
  (comportement voulu, aucune valeur inventée).
- L'écran de comparaison et le détail d'activité Santé importée ne sont pas
  capturés automatiquement (pas de données Santé sur simulateur) ; leur
  re-stylage suit les mêmes composants charte.
