# IW-01-C03 — Validation automatisée

Date : 20 décembre 2026. Révision de base : `bf5ad2c`. Chaque ligne est
étiquetée avec son niveau de preuve (DIRECT = exécuté/lu sur cette machine).

## 1. Compilation

| Point | Statut | Preuve |
|---|---|---|
| Framework partagé (iOS 17 + watchOS 10, Swift 6 strict) | **OK** | `scripts/compile-check.sh` — DIRECT_IMPLEMENTATION |
| Application iOS (simulateur) | **OK** | idem |
| Extension watchOS (simulateur) | **OK** | idem |
| Build Xcode watchOS générique (arm64 + x86_64) | **OK** | `xcodebuild -scheme iWorkout-Watch -destination "generic/platform=watchOS Simulator"` — BUILD SUCCEEDED, DIRECT |
| Build device iOS (Debug, signature auto) | **OK** | `./scripts/deploy-devices.sh build` — BUILD SUCCEEDED, DIRECT |
| Build device watchOS (Debug, signature auto, arm64_32 + arm64) | **OK** | idem — BUILD SUCCEEDED, DIRECT |
| `codesign --verify --deep --strict` (bundle iOS + bundle watch) | **OK** | vérifié par le script sur les deux bundles, DIRECT |
| Stabilité de signature vs build précédent | **OK** | seul le cdhash a changé (binaires modifiés) ; certificat/team/bundle/profils inchangés → aucune re-confiance requise, DIRECT |

Incident d'environnement (non lié au code) : le premier build device a échoué au
link de l'extension watch (« symbol(s) not found for architecture arm64_32 ») à
cause d'un fichier `.tbd` de liaison anticipée obsolète (datant d'un build
antérieur, sans les nouveaux symboles) conservé dans DerivedData. Purge de cet
artefact régénérable puis nouveau build : succès. Le binaire du framework
contenait bien les nouveaux symboles (vérifié au `nm` arm64_32).

## 2. Tests

| Point | Statut | Preuve |
|---|---|---|
| Tests hôte (Swift Testing) | **259/259 verts** (baseline C01 : 240 ; +19 nouveaux) | `scripts/run-host-tests.sh` — DIRECT |
| Tests simulateur iOS (iPhone 17, scheme iWorkout, inclut la cible watch) | **TEST SUCCEEDED — 259 tests / 50 suites** | `xcodebuild ... test` — DIRECT |

### Suites de tests nouvelles (4)

| Suite | Couverture |
|---|---|
| `VO2maxSelectorTests` (5 tests) | sélection du plus proche dans la fenêtre ±120 s ; hors fenêtre → nil ; borne inclusive ; liste vide ; fenêtre personnalisée |
| `SessionDetailPresenterTests` (8 tests) | faits normalisés séance iWorkout complète ; séance vide (indisponibilités, pas de crash) ; repli calculateurs sans analyse ; activité importée sans/sans enrichissement ; précision GPS primée par l'enrichissement ; splits basés sur la longueur du tracé quand la distance manque ; observation météo la plus proche |
| `HistoryCacheCompatTests` (3 tests) | JSON v1 (sans clés d'enrichissement) décodé avec dictionnaires vides ; roundtrip complet enrichissements + analyses ; défauts vides |
| `AnalysisSyncProtocolTests` (3 tests) | roundtrip demande d'analyse ; réponse acceptée (sidecar base64 restauré et décodable) ; réponse refusée (séance inconnue) |

## 3. Périmètre C02 (gelé)

| Point | Statut | Preuve |
|---|---|---|
| `project.yml` (signatures/équipes), schemes, scripts de déploiement | **inchangés** | diff git : seuls le pbxproj (régénéré par xcodegen, nouveaux fichiers uniquement) et les fichiers Swift de la mission sont modifiés — DIRECT |

## 4. Limitations de la validation automatisée

1. **Pas de runtime simulateur watchOS sur la machine de build** (uniquement le
   runtime iOS 27.3 installé) : aucune capture d'écran simulateur watch possible
   de ce côté. La validation visuelle repose sur la recette physique
   (`RECETTE-SERIES-7.md`) ; le build watchOS générique et les tests de la cible
   watch restent exécutés et verts.
2. **Profils de provisioning** : expiration 22/12/2026 (profils 7 jours d'équipe
   personnelle, limitation connue documentée depuis C01/C02) — reconstruire avant
   expiration ; sans impact sur la validité du code.
3. Les 5 cas de recette (iWorkout, app Exercice d'Apple, autre app, données
   partielles, sans iPhone/réseau) sont couverts en automatique dans la mesure du
   possible (tests de présentation, repli cache, protocole WC) mais exigent la
   confirmation physique Series 7 par l'utilisateur — voir `RECETTE-SERIES-7.md`.
