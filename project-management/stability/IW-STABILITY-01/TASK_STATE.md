# TASK_STATE — IW-STABILITY-01

Mission : stabilité de l'app iPhone — (P0) crash systématique à l'ouverture
du détail d'une séance ; (P1) perte de confiance développeur malgré la
corrective IW-01-C02. Base : `d277d00` (branche `fix/iw-01-deploy-fix`).

## Statut : TERMINÉE (validation physique complète)

## P0 — Crash détail de séance : CORRIGÉ

- **Cause racine** (DIRECT) : débordement de pile du thread principal
  (SIGSEGV sur la Stack Guard sous les 1008 Ko) pendant l'évaluation
  synchrone de `SessionDetailIOSView.body` au push NavigationStack —
  matérialisation différée d'un type variadique géant (TupleView 14 éléments,
  nom manglé ~4,5 Ko) via `__swift_instantiateConcreteTypeFromMangledNameV2`.
- **Correction** : découpage des 15 cartes en 3 sous-vues dédiées
  (`CardioRouteCards`, `MetricsCards`, `EnvironmentRecoveryCards`) ; symbole
  de la closure du body réduit de ~4,5 Ko à ~1,1 Ko ; aucun changement de
  comportement (ordre, identifiants, ancres conservés).
- **Preuve** : reproduction exacte avant correction sur l'iPhone
  (`test_15` → crash, .ips 192735 identique aux 4 crashes utilisateur) ;
  après correction `test_15` PASS ×3 et suite UI complète verte sur appareil.

## P1 — Confiance développeur : AUDITÉ

- Identité de signature strictement identique entre le build trusté (15:13)
  et le build incriminé (19:12) : certificat B, team, bundle, profil — seul
  le cdhash change (sans effet). Aucune anomalie de procédure identifiée.
- La re-confiance de 19:12 provient d'une installation alors que **l'app
  n'était plus présente sur l'iPhone** (suppression utilisateur ou éviction,
  INFERRED — question diagnostic formulée) : comportement inhérent à iOS.
- Mesure de durcissement : toute installation passe par
  `./scripts/deploy-devices.sh` ; en mode « Installation fraîche », prévoir
  une re-confiance unique.

## Vérifications finales

- Tests hôte 294/294 verts ; compile Swift 6 strict OK ; builds iOS + watchOS
  BUILD SUCCEEDED ; suite UI complète sur iPhone (16 tests) ; 3 mises à jour
  sur place sans prompt ; redémarrage complet → historique réel intact
  (10/10 séances ouvertes) et confiance conservée.

## Livrables

`project-management/stability/IW-STABILITY-01/` : RAPPORT.md,
ANALYSE-CRASH.md, AUDIT-SIGNATURE.md, MODIFICATIONS.md, TESTS.md,
VALIDATION.md, TASK_STATE.md (+ `crashes/*.ips` bruts, hors archive) ;
archive de revue `project-management/iWorkout-IW-STABILITY-01-review.zip`
(liste blanche stricte, contrôle automatique du contenu, masquage des
identifiants).

## À faire ensuite (hors périmètre)

1. Réponses utilisateur aux questions AUDIT-SIGNATURE.md §7 (clore la piste
   INFERRED).
2. Suppression du certificat A inutilisé (action utilisateur, C02 §6 A1).
3. Observation du renouvellement de profils du 22/12 (confiance au
   renouvellement, C02 §C6).
