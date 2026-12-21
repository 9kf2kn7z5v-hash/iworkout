# IW-STABILITY-01 — Modifications

Base : HEAD `d277d00` (branche `fix/iw-01-deploy-fix`). Diff total :
4 fichiers, +195/−58 lignes. Aucune réindentation ni reformatation de blocs
existants (diff minimal vérifié via `git diff`).

## M1 — Correction du crash P0 : découpage du body du détail (cause racine)

**Fichier** : `iOS/SessionDetailIOSView.swift` (+178/−58)

- Le body composait en une seule expression variadique un TupleView de
  14 éléments hétérogènes (15 cartes + ancres `.id()` + identifiants
  d'accessibilité + types opaques imbriqués) : la matérialisation différée de
  ce type (~4,5 Ko de nom manglé) en tête de pile saturée par le push
  NavigationStack déborde les 1008 Ko de pile du thread principal sur
  appareil (voir ANALYSE-CRASH.md §5).
- Les 12 cartes conditionnelles sont regroupées en **trois sous-vues
  dédiées**, ajoutées en fin de fichier (ordre imposé conservé) :
  - `CardioRouteCards` : Parcours (avec `route_preview_card`, déplacé ici),
    Allure/vitesse, FC, Zones cardiaques ;
  - `MetricsCards` : Performance/splits, Cadence, Puissance, Biomécanique ;
  - `EnvironmentRecoveryCards` : Altimétrie, VO2max, Météo, Sommeil
    précédent, Sommeil suivant+récupération, Qualité des données.
- Chaque sous-vue reçoit explicitement ses dépendances (`session`,
  `unitSystem`, `analysis`, `chartData`, binding `trackColorMode`, callback
  `onRefreshRecovery`) ; aucun accès implicite au modèle.
- **Aucun changement de comportement** : mêmes cartes, même ordre, mêmes
  identifiants de capture (`card-*`), mêmes ancres de navigation
  (`section-*`), mêmes messages d'indisponibilité. Seule conséquence
  secondaire positive : `chart_data` n'est plus évalué qu'une fois par rendu
  au lieu de jusqu'à cinq fois.
- Preuve binaire : le symbole exporté de la closure du body passe de ~4,5 Ko à
  ~1,1 Ko ; plus de métatype multi-Kilo à instancier au push.

## M2 — Tests de reproduction/stabilité (exigence « test reproduisant le crash »)

**Fichier** : `Tests/iWorkoutUITests/ScreensUITests.swift` (+59)

- `test_15_detail_open_stability` : mode démonstration, ouvre **10 fois de
  suite** le même détail avec retour à la liste ; échoue si l'app crashe à
  une ouverture. **Avant correction : « `fr.***.iworkout crashed` » sur
  l'iPhone (rapport .ips conservé). Après correction : TEST SUCCEEDED.**
- `test_16_real_sessions_open` : mode réel (aucun argument de
  vérification), ouvre jusqu'à **20 séances différentes** de l'historique
  réel (importées Santé, anciennes ou incomplètes comprises) et vérifie la
  survie de l'app à chaque ouverture.

## M3 — Signature des cibles de tests pour l'appareil physique

**Fichiers** : `project.yml` (+6) et `iWorkout.xcodeproj/project.pbxproj`
(+10, régénération xcodegen déterministe)

- Ajout de `DEVELOPMENT_TEAM` (même team que l'app) aux cibles
  `iWorkoutUITests` et `iWorkoutSharedTests` : requis pour signer les bundles
  de tests sur iPhone physique (la suite UI ne tournait qu'en simulateur
  avant, où la signature est absente). Aucun bundle ID, team applicative ni
  type de produit modifié.

## Non-modifications (périmètre)

- Aucun script de déploiement/signature modifié (l'audit P1 n'a révélé aucune
  anomalie de procédure — voir AUDIT-SIGNATURE.md §5).
- Aucune source du framework partagé, de l'app Watch ni des autres écrans iOS
  modifiée.
- Aucun certificat généré/révoqué, aucune désinstallation, aucune donnée
  utilisateur effacée.
