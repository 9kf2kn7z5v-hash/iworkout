# IW-01-DEPLOYMENT — TASK_STATE (mémoire de mission)

**Statut : EN COURS** (20/12/2026 ~14:00). Phase 2 (signature/installation) terminée
côté agent ; validation physique utilisateur en cours (étapes A/B/C demandées).

## Mandat (résumé)

Procédure reproductible de compilation, installation et lancement d'iWorkout sur
iPhone 16 Pro + Apple Watch Series 7 (watchOS 26) : sauvegarde de référence, audit de
configuration vs template officiel, signature/équipes gratuites, scripts consolidés,
validation physique, non-régression (219 tests, Swift 6 strict), livrables dans
`project-management/deployment/` + archive de revue.

## Jalon par jalon

| # | Jalon | Statut | Preuve |
|---|---|---|---|
| 0 | Commit de référence (état v2-analysis inclus) | FAIT | commit `981164f`, aucun secret/artefact (scan + gitignore global *.log) |
| 1a | Audit configuration (targets, schemes, bundle IDs, entitlements, plists, profils, architectures) | FAIT | DIAGNOSTIC.md D1–D13 |
| 1b | Comparaison template officiel Xcode 27.3 | FAIT (lecture templates) + À COMPLETER (projet RefWatch) | DIAGNOSTIC §3/§4 ; test H1 |
| 1c | Corrections configuration avérées | FAIT | CORRECTIONS.md C1–C6 (project.yml, plists) |
| 1d | HealthKit / localisation réellement nécessaires | FAIT | C3/C4 + DIAGNOSTIC D5/D6 |
| 2a | Origine du profil watchOS incorrect | FAIT | DIAGNOSTIC D1 (auto-signing équipe gratuite → App IDs plateforme iOS ; SDKROOT écarté) ; H1 en test |
| 2b | Signatures bundles + frameworks vérifiées | FAIT | TESTS-BUILDS §4 |
| 2c | Expiration des profils détectée | FAIT | 22/12/2026 ; avertissement < 3 j dans le script |
| 2d | Bundle compagnon propre (sans duplication) | FAIT (build) / EN ATTENTE (détection app Watch) | PlugINS/ unique ; capture app Watch ; test H2 |
| 2e | Reproductibilité (XcodeGen + DerivedData neuve) | FAIT | TESTS-BUILDS §3 |
| 2f | Installation standard (devicectl = voie Xcode CLI) | FAIT iPhone+montre | VALIDATION-PHYSIQUE §1/§2 |
| 2g | Installation depuis l'app Watch | BLOQUÉ équipe gratuite (D1) ; état en cours visible en capture | H1/H2 |
| 3 | Scripts consolidés, UDID retirés, erreurs explicites, procédure documentée | FAIT | CORRECTIONS §3 + PROCEDURE-INSTALLATION.md |
| 4 | Validation physique (lancements, WC, HealthKit, séance, WeatherKit) | EN ATTENTE UTILISATEUR | VALIDATION-PHYSIQUE.md |
| 5 | Non-régression : 219 tests + compilations Swift 6 strict | FAIT | TESTS-BUILDS §1/§2 |
| 6 | Livrables + archive zip | EN COURS | 4 rapports écrits ; zip final après validation physique |

## Décisions

- XcodeGen reste la source de vérité : les deux patches post-génération sont remplacés
  par des options natives (`copy` plugins, `run.executable`/`macroExpansion`) —
  scripts de patch supprimés.
- `post-process-ios-app.py` conservé provisoirement : tranché par H2 (détection du
  compagnon en layout natif PlugINS/). La capture de 13:50 montre iWorkout dans la
  liste de l'app Watch avec un indicateur d'installation — signe positif, confirmation
  utilisateur attendue.
- Type de produit watch conservé (`application` générique) : `watchapp2` reproduit
  « Multiple commands produce » sous Xcode 27.3 (binaire stub SDK).
- Aucune source applicative modifiée : corrections purement configuration.
- WeatherKit : pas d'entitlement (impossible en gratuit, erreur directe Xcode) ;
  dégradation silencieuse documentée ; code inchangé.

## À ne pas faire sans autorisation

- Achat d'abonnement / changement d'équipe / effacement d'appareil.
- Suppression de `post-process-ios-app.py` avant le résultat H2.
- Push Git (aucun push demandé par la mission).
- Toute modification hors périmètre (design, algorithmes sportifs).

## Reprendre cette mission

1. Relire ce fichier + `checkpoint.json` (même dossier) + le mandat (message initial).
2. État Git : `git log --oneline -3` (référence `981164f`), `git status`.
3. Retours utilisateur attendus : B (trust+lancement iPhone, app Watch), C (séance,
   localisation, historique, météo), A (RefWatch créé → le compiler et inspecter le
   profil généré : `security cms -D` sur le .mobileprovision produit).
4. Selon H2 : supprimer ou conserver `post-process-ios-app.py`, mettre à jour
   PROCEDURE-INSTALLATION.md.
5. Finaliser VALIDATION-PHYSIQUE.md, captures/, archive zip (liste blanche stricte :
   rapports + captures ; masquage team IDs/UDID/préfixe bundle), commit final.
