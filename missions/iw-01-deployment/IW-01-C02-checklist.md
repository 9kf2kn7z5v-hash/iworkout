# IW-01-C02 — Approbation développeur récurrente (checklist persistante)

Mandat : ne plus demander d'approbation manuelle systématique à chaque mise à jour.
Source de vérité : ce fichier + checkpoint.json. À mettre à jour après chaque étape.

Arbitrage 20/12 : ce mandat est **IW-01-C02** ; l'ID C01 est réservé au mandat
crash Watch / installation 99 % / historique (dossier `missions/iw-01-c01/`,
livrables `corrective-01/`). Rapports, checklists et archives séparés. Les
modifications de la session C01 sont préservées intactes.

## Exigences du mandat

| # | Exigence | Statut | Preuve |
|---|---|---|---|
| E1 | Vérifier la stabilité du certificat, du Team ID et des bundle identifiers entre deux builds | FAIT | builds 1+2 : certificat 6DEB6E…/team/bundle/profil inchangés (logs c01-build1/2.log) |
| E2 | Vérifier si le script désinstalle l'application avant de la réinstaller | FAIT | grep uninstall = 0 occurrence ; devicectl install = remplacement sur place |
| E3 | Privilégier les mises à jour sur place, sans suppression des données ni des profils existants | FAIT | note_install_mode() loggue « mise à jour sur place » ; aucun uninstall dans le flux |
| E4 | Éviter toute régénération inutile des profils et certificats | FAIT | allowProvisioningUpdates ne force rien tant que le profil est valide ; post-process aligné sur l'identité Xcode ; 2 builds sans régénération (mêmes UUID profils) |
| E5 | Tester trois déploiements successifs et vérifier la conservation de la confiance développeur | FAIT (provisoire) | 3× all : signatures stables, 6/6 lancements OK (logs c01-deploy1/2/3.log) — builds contenant les modifs en cours de C01 ; **à refaire après stabilisation C01 sur une révision applicative identifiée** |
| E6 | Documenter les limitations inhérentes au compte gratuit | FAIT | livrative corrective-02 §4 (L1–L6) |
| E7 | Identifier et éliminer les causes ÉVITABLES de perte de confiance (arbitrage) | EN COURS | livrative §6 (A1–A4) : A2/A3 éliminées (verrou + identité exacte) ; A1 (2 certificats) attend l'action utilisateur ; A4 documentée |
| E8 | Ne pas compiler/déployer en concurrence depuis le même working tree (arbitrage) | FAIT (script) | verrou .deploy-lock/ testé (2e exécution refusée, verrou libéré après) |

## Étapes opérationnelles

- [x] Reprise de l'état disque (TASK_STATE, checkpoint, docs IW-01)
- [x] Vérification disponibilité appareils (devicectl : iPhone 16 Pro + Watch S7 connectés)
- [x] Audit état courant : 2 certificats Apple Development valides (2AE90C… avril 2027 ; 6DEB6E… déc. 2027) ; 6 profils expirant 22/12/2026 ; Xcode signe avec 6DEB6E… (le plus récent)
- [x] Build #1 via scripts/deploy-devices.sh build → empreinte de référence (certificat 6DEB6E…, team 33UUY9GC43, profils 805d2d84/327167cc)
- [x] Build #2 (incrémental) → « Signature ios stable » + « Signature watch stable »
- [x] (Build DerivedData neuve déjà couvert en phase 2 : .deploy-derived-fresh BUILD SUCCEEDED, même configuration)
- [x] E2 : grep uninstall dans scripts/ + confirmation sémantique in-place de devicectl
- [x] Renfort scripts/deploy-devices.sh : check_signing_stability() + note_install_mode() ; scripts/signing-fingerprint.py créé
- [x] E5 (provisoire) : 3 déploiements successifs (build+install+launch) sur iPhone + montre, vérif lancement (6/6 OK, PIDs confirmés)
- [x] E6 : livrative corrective-02/IW-01-C02-APPROBATION-DEVELOPPEUR.md (limites compte gratuit L1–L6)
- [x] Mise à jour PROCEDURE-INSTALLATION.md §3 (affirmation « change à chaque build » corrigée)
- [x] Arbitrage : renommage des livrables C01→C02 (dossier corrective-02/, checklist, rapport) ; séparation du mandat crash (C01) préservé intact
- [x] E8 : verrou anti-concurrence .deploy-lock/ dans deploy-devices.sh (testé : exécution concurrente refusée, verrou libéré après)
- [x] E7 (partiel) : causes évitables identifiées et traitées (A2/A3 éliminées, A4 documentée) — livrative §6
- [x] TASK_STATE.md + checkpoint.json à jour
- [x] git diff : diff minimal, aucun secret, aucune réindentation → commit `60f2c52` (9 fichiers C02 uniquement ; modifications de la session C01 préservées dans le working tree, non commitées)
- [ ] E7 (reste) : A1 — suppression du certificat A inutilisé (action utilisateur, après stabilisation C01)
- [ ] E5 (finale) : refaire les 3 déploiements successifs après stabilisation de C01, sur une révision applicative identifiée (commit)
- [ ] En attente utilisateur : confirmation données conservées ; observation 22/12 (renouvellement profils, même certificat)

## Décisions

- État des empreintes de signature conservé dans `.deploy-signing-state/` (racine repo, ignoré Git) :
  survit au purge de DerivedData, non versionné.
- Masquage des identifiants (team IDs, UDID, préfixe de bundle) dans les documents de revue,
  conformément à la convention IW-01 existante.
