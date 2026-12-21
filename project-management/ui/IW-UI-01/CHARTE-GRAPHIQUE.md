# Charte graphique iWorkout (IW-UI-01)

Identité visuelle « sportive premium » de l'application iPhone iWorkout.
Tous les tokens sont centralisés dans un unique fichier de thème
(`iOS/IWTheme.swift`) ; aucun écran ne déclare de couleur hors charte.

## 1. Palette

Couleurs dynamiques : chaque token possède une valeur claire et une valeur sombre.

| Rôle | Clair | Sombre |
|---|---|---|
| Fond général | `#F4F6F9` | `#0D1117` |
| Surface des cartes | `#FFFFFF` | `#171D27` |
| Texte principal | `#172033` | `#F5F7FA` |
| Texte secondaire | `#627086` | `#A6B0C0` |
| Accent principal | `#245EE8` | `#7199FF` |
| Séparateurs | `#E2E7EF` | `#2A3443` |

### Couleurs sémantiques des métriques

Une métrique garde toujours la même couleur sur tous les écrans
(listes, graphiques, cartes, légendes) :

| Métrique | Couleur | Clair | Sombre |
|---|---|---|---|
| Distance | bleu | `#245EE8` | `#7199FF` |
| Allure | orange | `#C2620A` | `#FFB454` |
| Fréquence cardiaque | rouge | `#DC2626` | `#F87171` |
| Puissance | violet | `#7C3AED` | `#A78BFA` |
| Cadence | turquoise | `#0D9488` | `#2DD4BF` |
| Altimétrie | vert | `#16A34A` | `#4ADE80` |

### Zones cardiaques Z1→Z5

Progression bleu → rouge : `#3B82F6`, `#16A34A`, `#CA8A04`, `#EA580C`, `#DC2626`
(clair) ; `#60A5FA`, `#4ADE80`, `#FACC15`, `#FB923C`, `#F87171` (sombre).
Utilisées par la barre de zones du détail de séance et les pastilles des Réglages.

## 2. Dimensions

| Jeton | Valeur | Usage |
|---|---|---|
| Marge horizontale écran | 16 pt | toutes les listes de cartes |
| Espacement entre sections | 24 pt | séparation des blocs d'un écran |
| Espacement entre cartes | 12 pt | grilles de métriques |
| Padding interne carte | 16 pt | contenu des cartes |
| Arrondi carte | 16 pt | toutes les surfaces |
| Arrondi bouton | 12 pt | boutons secondaires |
| Zone tactile minimale | 44 pt | cibles interactives |
| Carte du parcours (détail) | 210 pt de haut | miniature plein format |
| Miniature de liste | 64 × 64 pt | cartes compactes |

## 3. Typographie

Chiffres monospacés partout où une valeur est comparable (distances, allures,
durées, bpm, watts). Design « rounded » pour les grandes valeurs.

| Jeton | Taille / graisse | Usage |
|---|---|---|
| Valeur héro | 40 pt bold rounded | distance en tête de détail, synthèse semaine |
| Valeur de carte | 24 pt semibold rounded | métriques principales des cartes |
| Valeur secondaire | 22 pt medium rounded | progression, secondaires |
| Titre de section | 20 pt semibold | en-têtes de cartes |
| Libellé | 13 pt regular | sous-titres, annotations |
| Libellé appuyé | 14 pt medium | titres de lignes, statuts |

Dynamic Type : les tailles sont posées en points via les styles système ;
l'accessibilité suit les réglages iOS par défaut (pas de taille verrouillée).

## 4. Navigation

TabView à quatre onglets, accent appliqué à la tab bar :

| Onglet | Icône SF Symbols |
|---|---|
| Accueil | `house.fill` |
| Activités | `figure.run` |
| Statistiques | `chart.bar.xaxis` |
| Réglages | `gearshape` |

Chaque onglet possède sa propre pile de navigation ; les safe areas sont
respectées sur tous les écrans (aucun contenu sous le Dynamic Island ou la
tab bar).

## 5. Modes clair et sombre

Les deux modes sont entièrement supportés (tous les tokens sont dynamiques).
En production, l'app suit le réglage système. Pour les captures de vérification
simulées, l'apparence est forcée par argument de lancement dédié
(voir `TESTS.md`) car le simulateur headless ne suit pas le réglage système.

## 6. Règles d'usage

- Aucune couleur hors palette ; toute nouvelle métrique choisit un token existant.
- État « indisponible » : note compacte avec icône et message factuel, jamais de
  valeur inventée ni de placeholder numérique.
- Les séparateurs fins utilisent le token séparateur (jamais gris système brut).
- Les graphiques partagent un style commun : grille discrète au coloris
  séparateur, libellés d'axes 10 pt, hauteur standardisée.
