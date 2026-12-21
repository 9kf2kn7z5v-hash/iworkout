# IW-STABILITY-01 — Rapport de mission

**Status** : TERMINÉE — P0 corrigé et prouvé sur appareil ; P1 audité avec
une piste résiduelle INFERRED (question utilisateur formulée).

## Objective

1. **(P0)** Diagnostiquer et corriger le crash systématique à l'ouverture du
   détail d'une séance sur l'iPhone physique, sans masquer le problème ni
   supprimer de fonctionnalités ; reproduire le crash par un test AVANT
   correction.
2. **(P1)** Identifier pourquoi la confiance développeur a été perdue malgré
   la corrective IW-01-C02, distinguer limitations inhérentes au compte
   gratuit et anomalies de procédure.
3. Validation physique complète sur l'iPhone réel sans effacement,
   livrables dans `project-management/stability/IW-STABILITY-01/`, archive
   de revue à liste blanche stricte.

## Repository state

Branche `fix/iw-01-deploy-fix`, base `d277d00` (mission précédente
IW-UI-01-C02 terminée et commitée). Arborescence propre au démarrage (seuls
les caches de build locaux non suivis). Aucun commit créé dans cette mission
(non exigé par le mandat) ; le diff complet est documenté dans
MODIFICATIONS.md.

## Files

| Fichier | Nature |
|---|---|
| `iOS/SessionDetailIOSView.swift` | **Correction P0** : découpage des 15 cartes en 3 sous-vues (`CardioRouteCards`, `MetricsCards`, `EnvironmentRecoveryCards`) |
| `Tests/iWorkoutUITests/ScreensUITests.swift` | `test_15_detail_open_stability` (reproduction/crash) + `test_16_real_sessions_open` (séances réelles) ; ajustements de harness documentés |
| `project.yml` (+ pbxproj régénéré) | `DEVELOPMENT_TEAM` sur les deux cibles de tests (signature de la suite UI sur appareil physique) |
| `scripts/review-archive.py` | Nouveau : générateur d'archive de revue à liste blanche stricte avec contrôle automatique du contenu final |
| `project-management/stability/IW-STABILITY-01/*` | Livrables : RAPPORT, ANALYSE-CRASH, AUDIT-SIGNATURE, MODIFICATIONS, TESTS, VALIDATION, TASK_STATE + `crashes/*.ips` bruts (hors archive) |
| `missions/iw-stability-01/checkpoint.json` | Checkpoint de mission maintenu |

Aucun script de déploiement/signature modifié ; aucune source du framework
partagé, de l'app Watch ou d'un autre écran modifiée.

## Evidence

- 5 rapports de crash .ips récupérés de l'iPhone via `devicectl` (4 tentatives
  utilisateur + 1 reproduction automatisée avant correction), mécaniquement
  identiques : SIGSEGV KERN_PROTECTION_FAILURE sur la Stack Guard, 152
  frames, tête de pile = démanillage d'un type instancié depuis son nom
  manglé depuis la closure du body (ANALYSE-CRASH.md §3-4).
- Preuve binaire : symbole exporté de la closure du body ~4,5 Ko avant →
  ~1,1 Ko après correction (mesuré par `nm` sur le dylib).
- Reproduction avant correction : `test_15` sur iPhone → « fr.***.iworkout
  crashed » (22 s) ; après correction : PASS (10 ouvertures sans crash),
  confirmé ×3 dont 2 fois dans la suite complète.
- Audit P1 : empreintes de signature comparées avec l'outil existant
  (certificat, série, team, bundle, profil) — identité strictement identique
  entre le build trusté de 15:13 et le build de 19:12 (AUDIT-SIGNATURE.md §2).
- Batterie physique : 3 mises à jour sur place sans prompt ; 7 mises à jour
  cumulées + 1 redémarrage complet sans prompt ; données locales conservées
  (vérification directe de l'arborescence du conteneur) ; historique réel
  intact post-redémarrage (10/10 séances ouvertes).

## Validation

Voir VALIDATION.md (batterie imposée point par point). Synthèse : tests hôte
294/294 verts, compile Swift 6 strict OK, builds iOS + watchOS BUILD
SUCCEEDED, suite UI complète sur iPhone, crash P0 éliminé sur appareil.

## Security / Confidentiality

- Aucune donnée réelle transmise : identifiants masqués dans tous les
  livrables communicables (team IDs, UDID, préfixe de bundle, empreintes
  partielles, noms d'appareils).
- Les rapports de crash bruts (.ips) restent dans le dossier local de
  mission, **exclus de l'archive** (hors liste blanche) ; leur contenu est
  synthétisé de façon anonymisée dans ANALYSE-CRASH.md.
- `CONFIDENTIALITY_REVIEW=PASS` (contrôle automatique par
  `scripts/review-archive.py` sur le contenu final de l'archive).

## Problems

- Le simulateur ne reproduit pas le crash P0 : toute validation de stabilité
  des écrans complexes doit désormais se faire sur appareil physique.
- Lenteur transitoire post-redémarrage en mode Debug (premier détail lourd,
  sans crash) : fenêtre de test adaptée (30 s) ; à surveiller en Release.
- État incrémental corrompu de `.deploy-derived` (fichier de liaison obsolète)
  rencontré pendant la mission : purge du cache de build + rebuild propre ;
  comportement connu déjà documenté dans le verrou anti-concurrence du script
  de déploiement.

## Decisions

- Correction par découpage structurel du body (cause racine) plutôt que par
  contournement : aucune fonctionnalité supprimée, ordre et identifiants de
  capture conservés.
- `DEVELOPMENT_TEAM` ajouté aux cibles de tests : indispensable à la
  validation physique par la suite UI ; aucune autre cible touchée.
- Aucun script de déploiement modifié : l'audit P1 n'a révélé aucune anomalie
  de procédure ; le durcissement passe par la procédure (toujours passer par
  `./scripts/deploy-devices.sh`).

## Risks

- Piste P1 « app absente de l'iPhone entre 15:13 et 19:12 » reste INFERRED
  (non observable a posteriori) : réponses utilisateur requises
  (AUDIT-SIGNATURE.md §7).
- Profils 7 jours expirant le 22/12 : renouvellement à observer (confiance au
  renouvellement non encore mesurée — C02 §C6).

## Git summary

Aucun commit (non exigé par le mandat). Diff en attente de validation :
4 fichiers sources (+195/−58) + nouveaux livrables et script d'archive.

Mission work has stopped. No next mission was started.
