# IW-00-AUDIT — État de mission (mémoire opérationnelle)

**Statut : TERMINÉE** (20/12/2026). Audit lecture seule du projet iWorkout.
Aucune suite sans directive explicite.

## Mandat

9 rapports `01`→`09` + captures + archive zip dans `project-management/audit/`.
Contraintes : aucune modification applicative ; niveaux de preuve ; français ;
masquage (team IDs, email, UDID) ; archive de revue = liste blanche uniquement
(règle permanente AGENTS.md, écart vs mandat documenté dans 09).

## Livrables produits (vérifiés)

| Fichier | Contenu |
|---|---|
| `project-management/audit/01-ETAT-PROJET.md` | Git, arborescence, versions, dépendances, dette, écart README/plists localisation |
| `project-management/audit/02-ARCHITECTURE.md` | Diagrammes Watch/iPhone, cibles, persistance JSON, synchro WC, concurrence @MainActor |
| `project-management/audit/03-INVENTAIRE-FONCTIONNEL.md` | W1–W15, I1–I15, T1–T3 avec statuts + 7 défauts consolidés |
| `project-management/audit/04-CATALOGUE-METRIQUES.md` | 28 familles : source HealthKit, formule, unités, fréquence, persistance, S7, tests + 12 valeurs estimées/arbitraires classées par risque |
| `project-management/audit/05-DIAGNOSTIC-WATCH.md` | C1–C6 confirmées, H1–H3 hypothèses ; cause racine = profils sans plateforme watchOS ; fix = compte payant + App ID watchOS |
| `project-management/audit/06-AUDIT-UI-UX.md` | 4 captures vérifiées, U1–U10, limites de capture documentées (pas de runtime watchOS, pas d'automatisation GUI, mode sombre non capturable) |
| `project-management/audit/07-QUALITE-TECHNIQUE.md` | Code mort, D1–D10 duplications, concurrence, warnings H1–H9, cartographie des trous de tests |
| `project-management/audit/08-TESTS-BUILDS.md` | 4 exécutions DIRECT : 219/219 (hôte + simulateur), compile-check OK, build watch OK ; 7 warnings distincts |
| `project-management/audit/09-SYNTHESE.md` | Synthèse structurée, CONFIDENTIALITY_REVIEW=PASS, ligne d'arrêt finale |
| `project-management/audit/screenshots/` | ios-00…ios-03 (clair, fixtures synthétiques explicitées) |
| `project-management/iWorkout-IW-00-AUDIT-review.zip` | 13 entrées (9 md + 4 png), contenu vérifié après génération |

## Preuves clés

- Tests : 219/219 verts hôte macOS et simulateur iPhone 17 (iOS 27.3) — logs
  `/private/var/folders/…/opencode/iw00-{host-tests,compile-check,sim-tests,watch-build}.log`.
- Builds : framework iOS/watchOS + apps iOS/watchOS compilent sans erreur
  (Swift 6 strict).
- Provisioning : 6 profils locaux tous `[iOS, xrOS, visionOS]`, expiration
  22/12/2026 ; aucun profil watchOS → refus « not trusted » de l'app Watch.
- Périmètre : aucun fichier applicatif modifié depuis le démarrage (find -newer).

## Décisions

- Zip liste blanche (prévalence AGENTS.md sur la demande de zip complète).
- Pas de téléchargement de runtime watchOS sans autorisation.
- Pas de régénération XcodeGen ; builds directs depuis l'xcodeproj existant.
- Hypothèses du diagnostic Watch séparées des faits (05 §9) ; contournement
  devicectl présenté comme non définitif.

## À ne pas faire sans autorisation

- Toute correction (clés NSLocation, restauration réglages watch, compte payant…).
- Commit/push (working tree phase F = travail utilisateur, intact).
- Téléchargement de runtimes, actions GUI Xcode, accès au portail Apple.
