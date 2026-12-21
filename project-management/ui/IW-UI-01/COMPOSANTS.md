# Composants de la refonte (IW-UI-01)

Composants réutilisables créés ou réécrits pour la charte, et leur usage.
Aucune bibliothèque UI externe : SwiftUI natif + Charts + MapKit uniquement.

## Fichiers

| Fichier | Contenu |
|---|---|
| `iOS/IWTheme.swift` | Tokens palette / dimensions / typographie + fond d'écran standard |
| `iOS/DesignComponents.swift` | Composants partagés de la charte |

## Composants partagés (`DesignComponents`)

### SectionCard
Carte de section : en-tête avec icône teintée + titre 20 pt semibold, contenu
arbitraire dans une surface arrondie 16 pt. C'est le conteneur standard de
toutes les sections des écrans (remplace l'ancienne section brute).

### MetricCard
Carte métrique compacte : libellé 13 pt secondaire, valeur monospacée
(24 pt semibold ou 22 pt medium selon la taille demandée), icône optionnelle
teintée par la couleur sémantique de la métrique. Utilisée en grille
(synthèse semaine, résumé de séance, live, statistiques).

### UnavailableNote
État indisponible compact : icône + message factuel en texte secondaire.
Utilisé systématiquement quand une donnée n'existe pas pour la séance —
jamais de valeur inventée ni de cellule vide.

### DetailRow
Ligne libellé / valeur (libellé secondaire à gauche, valeur monospacée à
droite). Standard pour toutes les listes d'informations (device, batterie,
connectivité, qualité GPS, sommeil, météo…).

### RouteThumbnail
Miniature carrée (64 pt) du parcours réel : tracé normalisé dessiné hors ligne
sur un contexte de rendu UIKit (pas de carte interactive par cellule), départ
vert / arrivée rouge, fond suivant l'apparence courante (clair/sombre) et mis
en cache. Rendu déterministe, utilisable dans les listes sans coût réseau.

### HeartRateZoneBar
Barre horizontale proportionnelle au temps passé dans chaque zone cardiaque
(bornes enregistrées avec la séance), couleurs Z1→Z5 de la charte, légende
chiffrée par zone (durées réelles uniquement).

### SplitRow
Ligne de split kilométrique : index, allure, vitesse, FC moyenne, cadence,
dénivelé ; mise en avant (fond accent léger) du meilleur kilomètre.

### ChartStatChips
Rangée d'indicateurs min / moyenne / max sous un graphique, teinte sémantique
de la métrique, valeurs calculées sur les points réellement enregistrés.

## Écrans

| Écran | Fichier | Points clés |
|---|---|---|
| Racine (TabView) | `iOS/ContentView.swift` | 4 onglets charte, pile par onglet, accent |
| Accueil | `iOS/HomeView.swift` | synthèse semaine (distance héro + barres 7 j), dernière course, progression 7 j / 28 j / annuelle, 3 séances récentes + accès historique, bandeau live |
| Activités | `iOS/ActivitiesView.swift` | filtres Semaine/Mois/Année/Tout, groupement par mois, cartes compactes avec miniature, import Santé + comparaison conservés |
| Détail de séance | `iOS/SessionDetailIOSView.swift` | ordre imposé : en-tête → distance héro → carte 210 pt (Uni/Allure/FC) → résumé → graphiques → zones → splits → biomécanique → altimétrie → météo → sommeil/récupération → qualité des données → médias |
| Sections d'analyse | `iOS/SessionAnalysisSections.swift` | performance (splits + temps standards), analyse cardiaque (zones, dérive, découplage, TRIMP), biomécanique, météo, qualité des données, médias, sommeil/récupération — toutes re-stylées charte |
| Graphiques synchronisés | `iOS/SynchronizedChartsView.swift` | 8 blocs FC/allure/cadence/puissance, curseur synchronisé conservé, style commun, chips min/moy/max |
| Statistiques | `iOS/StatsDashboardView.swift` | sélecteur de période, synthèse filtrée, barres distance/durée, tendances allure/FC, VO2max HealthKit, records, charge 7 j / 28 j |
| Réglages | `iOS/SettingsView.swift` | Form natif, 6 groupes (voir MODIFICATIONS.md) |
| Suivi live | `iOS/LiveSessionView.swift` | extrait de l'ancien écran de suivi, restylé charte, mêmes commandes pause/reprise/arrêt vers la montre |
| Détail activité Santé | `iOS/HealthWorkoutDetailIOSView.swift` | re-stylé charte (cartes, graphiques colorés, états indisponibles) |
| Comparaison | `iOS/SessionComparisonView.swift` | grilles métriques et splits re-stylées charte |

## Supprimés

- `iOS/RunTabView.swift` (vieux tab « Course » : suivi + réglages rapides)
- `iOS/HistoryListView.swift` (vieux historique en liste plate)
- `iOS/StatsView.swift` (vieux tableau de bord)

Leur contenu utile est redistribué : suivi → LiveSessionView, historique →
Activités, stats → StatsDashboardView, réglages rapides → Réglages.
