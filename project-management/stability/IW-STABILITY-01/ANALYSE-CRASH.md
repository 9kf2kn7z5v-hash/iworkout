# IW-STABILITY-01 — Analyse du crash P0 (détail de séance)

Date : 20 décembre 2026. Appareil : iPhone 16 Pro (UDID masqué), iPhone OS 27.4
(24D5036h, beta). Xcode 27.3, build Debug, Swift 6 strict. Identifiants masqués
par convention de revue (team IDs, UDID, préfixe de bundle, empreintes
partielles).

## 1. Révision du build installé (exigence §1.1)

Le build installé sur l'iPhone à 19:12 le 20/12 est **identifié avec certitude**
par correspondance d'UUID Mach-O entre les rapports de crash et le binaire local :

| Image | UUID du crash | UUID du binaire local | Verdict |
|---|---|---|---|
| iWorkout (exécutable) | `d3676dca-…` | identique (`.deploy-derived-device/Build/Products/Debug-iphoneos/iWorkout.app/iWorkout`) | égal |
| iWorkout.debug.dylib | `de12207d-…` | identique | égal |
| iWorkoutShared | `2eaf9a40-…` | identique | égal |

- Build local : `.deploy-derived-device`, bâti le 20/12 à 19:11–19:12 depuis
  HEAD `d277d00` (branche `fix/iw-01-deploy-fix`), soit **après** la refonte
  IW-UI-01-C02 (`57212b5`) — le build contient donc bien les 15 cartes du
  détail.
- Niveau de preuve : DIRECT (UUID lus dans les .ips et via `dwarfdump --uuid`).

## 2. Rapports de crash récupérés (exigence §1.3)

Récupérés depuis l'iPhone via `devicectl` (domaine `systemCrashLogs`), sans
intervention utilisateur :

| Fichier | Heure | Origine |
|---|---|---|
| `iWorkout-2026-12-20-191623.ips` | 19:16:23 | tentative utilisateur #1 |
| `iWorkout-2026-12-20-191625.ips` | 19:16:25 | tentative utilisateur #2 |
| `iWorkout-2026-12-20-191629.ips` | 19:16:29 | tentative utilisateur #3 |
| `iWorkout-2026-12-20-192422.ips` | 19:24:22 | tentative utilisateur #4 |
| `iWorkout-2026-12-20-192735.ips` | 19:27:35 | **reproduction automatisée** (`test_15_detail_open_stability` sur appareil, avant correction) |

Les cinq rapports sont **mécaniquement identiques** (mêmes exception, mêmes
frames applicatives, même binaire). Copies conservées dans `crashes/` (dossier
local de mission, hors archive : fichiers .ips bruts).

## 3. Mécanisme d'exception

```
EXC_BAD_ACCESS (SIGSEGV), KERN_PROTECTION_FAILURE
adresse en défaut : dans la région « Stack Guard » située IMMÉDIATEMENT sous
la pile du thread principal (1008 Ko) ; SP à ~16 Ko au-delà du garde-fou.
message runtime : « Could not determine thread index for stack guard region »
```

Lecture des régions mémoire (vmRegionInfo, 5/5 rapports) :

```
--->  Stack Guard    …-…4000   [  16K] ---/rwx
      Stack          …-…c000   [1008K] rw-/rwx   ← pile du thread principal
```

**Diagnostic : débordement de pile du thread principal (stack overflow)**, et
non pointeur corrompu ni concurrence : l'adresse en défaut est dans la page
protégée qui précède la pile, et le message runtime est celui émis par le
runtime Swift quand le SP franchit le garde-fou de pile.

## 4. Pile du thread fautif (152 frames, symboliquée)

Aucun dSYM n'existe pour ce build (builds xcodebuild Debug sans génération
dSYM vérifiée dans les trois DerivedData) ; la symbolisation a été faite sur le
binaire Debug lui-même (symboles exportés + DWARF), conformément à la
documentation Apple citée dans le mandat (« adding identifiable symbol names to
a crash report ») : les symboles Swift manglés du binaire ont été dé-manglés
(`swift-demangle`) pour identifier chaque closure.

Tête de pile (le haut = le plus récent) :

```
 0 libswiftCore      swift::Demangle::demangleType(...)
 1 libswiftCore      swift_getTypeByMangledName
 2 libswiftCore      swift_getTypeByMangledNameInContext2
 3 iWorkout          __swift_instantiateConcreteTypeFromMangledNameV2
 4 iWorkout          closure #1 in closure #1 in closure #1 in
                     SessionDetailIOSView.body.getter        (+2132)
 5-7 SwiftUICore     _VariadicView.Tree.init / VStack.init
 8 iWorkout          closure #1 in closure #1 in
                     SessionDetailIOSView.body.getter        (+548)
 9-10 SwiftUI        ScrollView.init
11 iWorkout          closure #1 in SessionDetailIOSView.body.getter (+1188)
12 SwiftUI          ScrollViewReader.body
13-120 SwiftUICore/AttributeGraph
               chaîne d'update du graphe d'attributs SwiftUI
               (StaticBody.updateValue, DynamicViewList.updateValue,
                DynamicContainerInfo.updateItems, preference combiners…)
121-133 SwiftUI/UIKit
               NavigationStackCoordinator.update →
               UIHostingController.configurePreferredTransition →
               ViewGraphRootValueUpdater._updateViewGraph
134-151 UIKit/runloop  UIApplicationMain → runApp → iWorkoutApp.$main
```

Position dans le temps : le crash survient **pendant le push NavigationStack**
vers le détail (frames 121-133) : SwiftUI évalue SYNCHRONEMENT le body de la
destination et résout toute sa chaîne de préférences dans la même pile d'appels.

## 5. Cause racine (fichier / méthode / ligne)

**Fichier** : `iOS/SessionDetailIOSView.swift`
**Méthode** : `SessionDetailIOSView.body` (lignes 47-134 avant correction),
plus précisément la closure de contenu du `VStack` (lignes 53-116).

Mécanisme complet :

1. Le body compose **en une seule expression variadique** un
   `TupleView` de 14 éléments hétérogènes : `header`, `section_nav`
   (optionnel), `SummaryCard`, puis un `_ConditionalContent` portant un
   `TupleView` de 12 cartes, chacune enveloppée de `ModifiedContent`
   (`.accessibilityIdentifier`) et/ou `.id()` — soit ~20 couches de types
   imbriqués.
2. Ce type composite contient des **types opaques** (`some View` retournés par
   `header`, `section_nav`, `route_preview_card`) : le compilateur ne peut pas
   référencer directement sa métadonnée et émet un thunk
   `__swift_instantiateConcreteTypeFromMangledNameV2` qui **ré-instantie le
   type à l'exécution depuis son nom manglé**.
3. Le nom manglé de ce type fait **~4,5 Ko** (mesuré sur le symbole exporté de
   la closure) : le dé-mangillage et la matérialisation de la métadonnée
   récursifs consomment une part importante de pile.
4. Cette matérialisation se produit en tête de pile **déjà saturée** par la
   chaîne AttributeGraph du push (~110 frames système) + les 3 closures Debug
   (-Onone, frames volumineuses) du body.
5. Total > 1008 Ko de pile principale → SIGSEGV sur la Stack Guard.

Le crash est donc **systématique et immédiat** à chaque ouverture du détail :
il se produit au premier push, avant tout affichage, indépendamment des
données de la séance (réelles ou de démonstration).

### Pourquoi le simulateur ne le reproduisait pas

La suite UI tournait 14/14 sur le simulateur avant correction (IW-UI-01-C02)
alors que l'appareil physique crashait à 100 %. La différence exacte (taille de
pile du thread principal du processus hôte vs appareil, profondeur de la
chaîne d'évaluation au moment du push, cheminement de rendu) **n'a pas été
mesurée directement** — niveau de preuve INFERRED. Conséquence opérationnelle
consignée : **tout écran complexe doit être validé sur l'appareil physique ;
le succès simulateur n'est pas une preuve de stabilité.**

### Comparaison avec la dernière version fonctionnelle (exigence §1.7)

Le body pré-C02 (référence `1fd1586`) composait ~10 éléments sans chaînes
`.id()`/`.accessibilityIdentifier()` par carte : le type variadique était
nettement plus petit et ne portait pas la même densité de types imbriqués. La
refonte C02 (15 cartes + identifiants de capture + ancres de navigation) a
poussé le type au-delà du seuil de pile de l'appareil. Les modifications C01
(formes, tokens) n'ont pas d'effet sur la taille du type.

## 6. Audit des pistes du mandat (§1 — pistes non diagnostiques)

Recherche ciblée sur le code C01/C02 (niveau DIRECT_SOURCE, fichiers lus) :

| Pistes | Constat |
|---|---|
| Swift Charts / domaines d'axes | Domaines catégoriques fixes (hypnogramme) ou bornés par les données ; aucun domaine forcé à zéro (corrigé C01) |
| Séries vides/partielles/incohérentes | Gardes `count >= 2` systématiques (ChartSeries, ElevationAnalyzer, SplitCalculator) ; états « indisponibles » affichés |
| NaN / infinis | Divisions toutes gardées (`> 0`, `span > 0`) ; valeurs absentes → optionnelles → cartes « indisponibles », jamais de zéro fictif |
| Divisions par zéro | Aucune division non gardée trouvée dans Metrics/Formats/Cartes (scan ciblé) |
| Index hors limites | Indexations après gardes de compte (ex. `series[count-1]` sous `count >= 2`) |
| Force unwraps | `first!`/`last!` tous sous garde `count >= 2` ; `endElevation!`/`startElevation!` assignés juste avant dans la même branche |
| Conversions HealthKit | Convertisseurs dédiés (HealthKitUnits) testés (HealthKitSafeUnitsTests) |
| Hypnogrammes | `HypnogramChart` : segments filtrés par rangée, domaine Y fixe, sélection bornée |
| Accès concurrents | Compilation Swift 6 strict OK (framework iOS+watchOS, app, extension) |
| Chargements asynchrones | `.task` MainActor ; `load_analysis` synchrone sur MainActor ; météo archivée en tâche distincte |
| Décodage/migration anciennes séances | `decodeIfPresent` + valeurs par défaut sur tous les champs optionnels ; compatibilité couverte (SchemaV2CompatTests, HistoryCacheCompatTests) |

**Aucune de ces pistes n'est la cause du crash** : la cause est le débordement
de pile par complexité de type (§5). Aucune anomalie supplémentaire exigeant
correction dans le périmètre n'a été identifiée.

## 7. Correction (cause racine, sans masquage)

Découpage des 15 cartes en **trois sous-vues dédiées** (`CardioRouteCards`,
`MetricsCards`, `EnvironmentRecoveryCards`) : le body du détail ne compose
plus un seul type variadique géant ; le nom manglé de sa closure passe de
~4,5 Ko à ~1,1 Ko (mesuré sur le symbole exporté du nouveau binaire), et la
matérialisation différée ne porte plus que sur de petits types (opaques
`header`/`section_nav`). L'ordre imposé des cartes, les identifiants de
capture et les ancres de navigation sont **conservés à l'identique** — aucune
fonctionnalité supprimée (voir MODIFICATIONS.md).

Preuves de la correction :
- Avant : `test_15_detail_open_stability` sur iPhone → « `fr.***.iworkout
  crashed` » (rapport `iWorkout-2026-12-20-192735.ips`, même mécanisme).
- Après : idem → **TEST SUCCEEDED**, 10 ouvertures successives sans crash.
