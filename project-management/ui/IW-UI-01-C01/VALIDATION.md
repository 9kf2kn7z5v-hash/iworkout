# Validation visuelle (IW-UI-01-C01)

Chaque capture des deux passes (clair + sombre, 25 par passe) a été inspectée.
Les données sont synthétiques (semis de vérification déterministe) ; le tracé
est une boucle générique. Aucune donnée réelle d'utilisateur.

## 1. P0 — cohérence allure (preuve avant/après)

| Écran | Avant (captures IW-UI-01) | Après (cette mission) |
|---|---|---|
| Résumé de séance | 5'32"/km | 5'32"/km (inchangé, correct) |
| Graphique allure (détail) | courbe ~19'20"/km, axes en secondes brutes | graduations 4'10" → 6'40"/km, courbe 4'50"–6'04"/km |
| Chips allure (détail) | valeurs brutes illisibles | Min 4'50" · Moyenne 5'23" · Max 6'04"/km |
| Impérial | non vérifié | 3'26"/mi, 3'41"/mi, 3'14"/mi sur les cartes |

L'allure moyenne instantanée (5'23") et l'allure globale (5'32", distance/durée)
sont du même ordre : cohérence rétablie entre résumé, graphique et synthèse.

## 2. P0-B — message vide

Capture `stats` (période Semaine, 3 séances semées) : graphiques distance et
durée présents, **aucun** « Aucune séance sur cette période ». La condition
partage la source de la synthèse : l'incohérence est structurellement exclue.

## 3. Accueil (clair + sombre)

- Carte Dernière course en grille 2 × 2 plate : distance | durée / allure | FC
  moyenne, icônes teintées charte, valeurs 22 pt, aucune carte imbriquée.
- Synthèse semaine, progression et bandeau live inchangés et conformes.

## 4. Activités (clair + sombre)

- Composition imposée respectée : miniature à gauche, distance 22 pt semibold,
  nom + date en texte secondaire, durée/allure/FC lisibles, source discrète
  (« Enregistrée sur Apple Watch », « Activité Santé · Apple Watch »).
- Aucun texte tronqué ; pastille d'alerte conservée sur la séance interrompue.
- L'activité Santé de vérification apparaît bien en 3e position (fixture Debug).

## 5. Détail de séance (clair + sombre)

- Ouverture : en-tête, puces de navigation rapide, **résumé principal**
  (distance héro + durée/allure/FC), puis carte du parcours — l'ordre imposé.
- Tab bar masquée ; bouton retour natif présent.
- Navigation rapide testée puce par puce : Performance, Cardio (analyse
  cardiaque/zones), Parcours (carte), Météo (observations + vent relatif),
  Récupération (état honnête « fenêtre de nuit non fermée »), captures dédiées.
- « Toutes les métriques » : 9 métriques restantes en 3 × 3, aucune duplication
  des 4 valeurs du résumé, aucune métrique supprimée.
- Graphiques : axes adaptés (bpm 120–180 sans zéro forcé, spm 168–174, W
  233–253, allure min:s inversée), chips formatées par métrique, curseur au
  point le plus proche.

## 6. Statistiques (clair + sombre)

- Ordre imposé vérifié de haut en bas : sélecteur de période, synthèse,
  graphiques (avec libellés d'axe km/h), évolution allure/FC, records, charge
  et régularité, indicateurs physiologiques **en dernier** (VO2max compact
  « Non disponible : une mesure HealthKit est nécessaire. » — plus de grande
  carte en tête).
- Bas d'écran capté (`stats_bottom`) dans les deux modes.

## 7. Écrans additionnels (nouveau cette mission)

- **Détail Santé importé** (`health_detail_*`) : en-tête avec source, carte du
  parcours, météo archive Open-Meteo, grille de statistiques ; tab bar masquée.
- **Comparaison** (`comparison`) : deux séances sélectionnées, tableau des
  métriques, avertissement de distances différentes, splits ; tab bar masquée.
- **Impérial bout-en-bout** (`home_imperial`, `activities_imperial`) : miles,
  min/mi, conversion exacte ; retour au métrique automatique en fin de test.
- **Textes agrandis XXXL** (`home_largetext`, `activities_largetext`) : titres
  et onglets agrandis sans troncature ni chevauchement ; contenu à tailles
  fixes conservé (charte).

## 8. Conclusion

Aucune anomalie visuelle résiduelle sur les 50 captures. Les deux anomalies P0
sont corrigées et prouvées par captures et tests hôte.
