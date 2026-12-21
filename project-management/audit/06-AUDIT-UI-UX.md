# IW-00-AUDIT — 06 · Audit graphique (UI/UX)

## 1. Méthode et environnement

- **Simulateur** : iPhone 17 (iOS 27.3) ; app installée depuis le build du 20/12
  (`.deploy-derived/Build/Products/Debug-iphonesimulator/iWorkout.app`).
- **Données** : 2 séances **synthétiques** générées par `.demo-sessions.py`
  (UUID `AAAA0001-…`, 5,2 km / 25 min et 8,1 km / 40 min, tracé fixe) injectées dans le
  conteneur de l'app — **explicitement des fixtures, aucune donnée réelle**.
- **Autorisation Santé** : pré-autorisée au niveau du simulateur (base HealthKit du
  simulateur, équivalent d'un « Autoriser ») pour pouvoir passer la feuille de permission
  sans interaction manuelle. La feuille elle-même est capturée (ios-00).
- **Mode démo** : `--demo-screen detail|stats` (fonctionnalité de l'app, inerte en
  production) pour ouvrir des écrans déterministes.

### Limites de capture (documentées)
- **Aucun runtime watchOS installé** sur cette machine → **aucune capture Apple Watch**
  possible sur simulateur. L'UI watch est documentée par lecture de code (03 §1) ; les
  captures physiques de la mission de déploiement (16/12) avaient validé l'affichage.
- **Pas d'automatisation GUI possible** dans cet environnement : l'app Simulator a été
  retirée d'Xcode 27 (remplacée par DeviceHub) et l'accessibilité macOS (AppleScript)
  est refusée à l'agent (TCC). Conséquence : seuls les écrans atteignables par arguments
  de lancement ont été capturés. Non capturés : liste Historique, Réglages, Comparaison,
  sheet d'export, détail d'activité Santé, écran live Course (nécessite une montre).
- **Mode sombre non capturable** : le simulateur iOS 27.3 n'a pas réagi aux méthodes
  standard (argument de lancement `-AppleInterfaceStyle Dark`, défaut global
  `AppleInterfaceStyle Dark` + redémarrage). Vérification code : l'app iPhone n'impose
  aucun `preferredColorScheme` et ne hardcode aucune couleur (couleurs sémantiques
  système) → le mode sombre suit le système (INFERRED, non vérifié visuellement).
  L'app **watch force `.dark`** (`preferredColorScheme(.dark)` dans `WatchApp` et
  `HomeView`) — choix assumé.

## 2. Captures réalisées (screenshots/)

| Fichier | Écran | Contenu vérifié |
|---|---|---|
| `ios-00-healthkit-prompt-light.png` | Feuille « Accès à Santé » | Demande granulaire iOS 27 : **15 rubriques** proposées, texte de justification NSHealthShareUsageDescription affiché |
| `ios-01-course-idle-light.png` | Onglet Course (idle) | Carte info (« Les séances démarrent sur l'Apple Watch »), 3 dernières séances (fixtures), carte Configuration (unités, FC repos/max TRIMP), barre 4 onglets |
| `ios-02-session-detail-light.png` | Détail de séance (fixture v1) | En-tête date + badge « Enregistrée sur watch », grille résumé 12 cellules, note « Série de distance dérivée du tracé GPS (séance enregistrée avant le schéma v2) », splits 6 km, meilleur/lent km, régularité, temps standards + mention « non homologués », toolbar export/recalcul |
| `ios-03-stats-light.png` | Statistiques | VO2max « Non disponible » + « Une mesure HealthKit est nécessaire » (comportement honnête), agrégats (2 séances, 13,3 km, 1:05:00, 4'53"/km), records + meilleurs temps 400 m→5 km, début section Charge/régularité |

## 3. Analyse par écran (captures + code)

### 3.1 Feuille de permission Santé (ios-00)
- Affiche 15 rubriques — **plus large que ce que revendique le README** (« lecture
  cardio/calories/distance/puissance/longueur de pas/VO2max, écriture workout »).
  Le catalogue (04) détaille chaque type demandé ; à harmoniser doc ↔ demandes réelles.
- Justifications NSHealth*UsageDescription affichées correctement.

### 3.2 Onglet Course — idle (ios-01)
- Points forts : hiérarchie claire, fixtures lisibles (date courte + distance + durée),
  configuration visible sans naviguer.
- Réserves : grande zone vide sous les cartes (acceptable en idle) ; l'écran **live**
  (non capturable sans montre) expose 11 cellules secondaires — densité élevée à
  surveiller en ergonomie (code : `RunTabView.live_view`).

### 3.3 Détail de séance (ios-02)
- Points forts : sections ordonnées, disclaimers visibles (série dérivée, temps
  interpolés non homologués), valeurs manquantes en « -- » (calories, VO2max —
  cohérent « jamais inventé »).
- **Incohérence d'affichage observée** : le résumé montre « Cadence moy. -- » tandis que
  le tableau de splits affiche « 172 spm » par segment. Cause : le résumé lit
  `avgCadence` (absent dans les fixtures v1) alors que les splits calculent la cadence
  par segment depuis `cadenceSamples`. Deux sources de vérité visuelles pour la même
  métrique — à clarifier (libellé ou calcul commun).
- « Pas 4300 » : valeur **estimée** (dérivée du tracé, fixture v1) affichée sans
  qualificatif — cf. 04 §6.

### 3.4 Statistiques (ios-03)
- Point fort : VO2max honnêtement « Non disponible » avec explication.
- **Problème de lisibilité confirmé sur capture** : la **tab bar flottante masque le
  titre « Charge/régularité »** (texte coupé derrière la barre) — le contenu défilable
  n'est pas protégé par un padding inférieur suffisant.
- **Asymétrie de grille** : la cellule « Calories actives -- » est orpheline sur sa
  ligne (grille 2 colonnes non équilibrée quand une valeur manque).
- Les meilleurs temps standards sont bien qualifiés « non homologués ».

### 3.5 Écrans non capturés (analyse code)
- **Historique** : liste unifiée iWorkout + activités Santé, badges d'interruption,
  toolbar Importer Santé / Comparer ; état vide `ContentUnavailableView`.
- **Comparaison** : pickers A/B, avertissement si distances différentes, grille 13
  métriques + splits A/B/écart.
- **Réglages** : Form (steppers zones avec écrêtage d'ordre croissant, TRIMP, unités).
- **Détail activité Santé** : grille 10 cellules cliquables → section détail + scroll
  animé ; carte plein écran au tap ; météo archive (⚠️ zéros par défaut — 04 §4.15).
- **Watch** : 2 onglets, thème sombre forcé, live compact (4 tuiles), boussole/vent en
  rose des vents, carte non interactive (pas de zoom — limitation ergonomique connue),
  détail réduit.

## 4. Incohérences graphiques et ergonomiques consolidées

| # | Constat | Gravité |
|---|---|---|
| U1 | Tab bar flottante qui masque le contenu en bas de page (Statistiques — titre « Charge/régularité » illisible sans défilement) | Moyenne |
| U2 | « Cadence moy. -- » au résumé vs « 172 spm » dans les splits (même écran) | Moyenne (confiance utilisateur) |
| U3 | Grilles orphelines quand une valeur est absente (« Calories actives -- » seule sur sa ligne) | Faible |
| U4 | Valeurs estimées affichées sans qualificatif (pas, vitesse dérivée, « meilleur rythme fiable ») | Moyenne (cf. 04 §6) |
| U5 | Section Médias toujours vide (fonction morte) occupant l'espace du détail | Faible |
| U6 | README : cadence live revendiquée sur la montre mais absente de l'UI watch (4 tuiles) | Moyenne (doc) |
| U7 | Unités impériales ignorées sur la montre (live toujours métrique) | Moyenne |
| U8 | Cartes watch non interactives (pas de zoom) | Faible (choix assumé) |
| U9 | 15 rubriques Santé demandées vs description plus étroite du README | Faible (doc/transparence) |
| U10 | `TARGETED_DEVICE_FAMILY: "1,2"` (iPad inclus) sans adaptation iPad vérifiée | Faible (à tester) |

## 5. Accessibilité

- Polices et icônes système (SF Symbols), couleurs sémantiques → compatibilité Dynamic
  Type attendue (INFERRED du code ; non testée faute d'automatisation).
- Contrastes des cartes grises/fond clair corrects sur les captures.
- Libellés français explicites sur les boutons ; les métriques utilisent des abréviations
  standard (bpm, spm, km/h).
- À vérifier manuellement : VoiceOver sur les graphiques (Swift Charts expose des
  descriptions par défaut partielles) et sur la carte MapKit.
