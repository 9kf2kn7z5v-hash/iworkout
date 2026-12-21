# IW-00-AUDIT — 09 · Synthèse de mission

**Statut : COMPLETED** — tous les livrables sont produits et vérifiés.

## Objective

Audit exhaustif en **lecture seule** du projet iWorkout (app de course Apple Watch
+ iPhone compagnon, Swift 6 strict / SwiftUI) pour préparer sa reprise sous
pilotage architectural externe : état du projet, architecture, inventaire
fonctionnel par plateforme, catalogue complet des métriques (sources, formules,
valeurs estimées/arbitraires), diagnostic de l'échec d'installation sur Apple
Watch Series 7 (watchOS 26), audit UI/UX avec captures, exécution réelle des
tests et compilations. Aucune correction, aucune autre mission.

## Repository state

- Branche `main`, HEAD `ec3480d`. Working tree **sale avant la mission**
  (phase F non commitée : 20 fichiers modifiés + fichiers non suivis) —
  considéré comme travail utilisateur, **intact** : aucun fichier applicatif
  n'a été modifié pendant l'audit (vérifié par horodatage après coup).
- La mission a seulement ajouté : `project-management/audit/` (rapports +
  captures) et `missions/iw-00-audit/` (checkpoint, état de mission).
- Aucun commit, aucun push, aucun fetch (mandat lecture seule).

## Structure (livrables)

```
project-management/audit/
├── 01-ETAT-PROJET.md          État git, arborescence, versions, dépendances, dette
├── 02-ARCHITECTURE.md         Diagrammes, cibles, persistance, synchro, concurrence
├── 03-INVENTAIRE-FONCTIONNEL.md  15 fonctions Watch + 15 iPhone + transverses, statuts
├── 04-CATALOGUE-METRIQUES.md  28 familles de métriques : source, formule, tests, S7
├── 05-DIAGNOSTIC-WATCH.md     Causes confirmées vs hypothèses (installation S7)
├── 06-AUDIT-UI-UX.md          Captures, analyse écran par écran, 10 incohérences
├── 07-QUALITE-TECHNIQUE.md    Code mort, duplications, concurrence, warnings, tests
├── 08-TESTS-BUILDS.md         4 exécutions réelles (219/219 verts, builds OK)
├── 09-SYNTHESE.md             Ce fichier
└── screenshots/               4 captures iPhone (simulateur, fixtures explicitées)
```

## Rules (contraintes appliquées)

- Lecture seule stricte sur le code applicatif : respecté (aucune modification
  depuis le démarrage de la mission, vérifié).
- Niveaux de preuve systématiques (DIRECT, DIRECT_SOURCE, INFERRED, …) ;
  hypothèses jamais présentées comme faits (cf. 05 §9).
- Réponses et livrables en français.
- **Écart documenté — archive de revue** : le mandat demandait une archive zip
  de la revue ; la règle permanente d'AGENTS.md (prévalente, non négociable)
  restreint les archives de revue à une **liste blanche** (rapports, captures,
  synthèses anonymisées). Le zip ne contient donc **ni sources, ni
  configurations, ni logs bruts**. Contenu réel du zip : les 9 rapports +
  4 captures (13 fichiers), vérifié après génération (`unzip -l`).

## Files (inventaire des livrables)

Voir « Structure » ci-dessus. Archive : `project-management/iWorkout-IW-00-AUDIT-review.zip`
(13 entrées : 9 `.md` + 4 `.png` — liste blanche uniquement).

## Evidence

| Affirmation clé | Niveau |
|---|---|
| 219/219 tests verts (hôte + simulateur), 4 builds OK | DIRECT (exécutés ce jour, logs conservés) |
| Profils 100 % plateforme iOS, expiration 22/12/2026, 6 profils | DIRECT_CONFIGURATION (profils lus localement) |
| Refus « not trusted » de l'app Watch | DIRECT (logs appconduitd 15/12, mission précédente) |
| Contournement devicectl fonctionnel | DIRECT (16/12, commit 0171082) |
| Portail Identifiers inaccessible en compte gratuit | DIRECT (vérifié 15/12) |
| watchkit2-extension désactivé ≥ cible 9.2 | DOCUMENTATION_APPLE (specs build Apple open source) |
| Cause du profil iOS (type de cible / historique App ID) | INFERRED (hypothèse H1, 05 §9) |
| Mode sombre iPhone suit le système | INFERRED (code : couleurs sémantiques, non vérifié visuellement) |
| Crash iOS sans clé NSLocation au moment de la demande | INFERRED (comportement standard Apple) |

## Validation

- [x] 9 rapports rédigés et relus intégralement.
- [x] 4 captures vérifiées visuellement une à une.
- [x] 4 exécutions (tests hôte, compile-check, tests simulateur, build watch)
  avec résultats réels consignés (08).
- [x] Zip généré sur liste blanche explicite + contenu final vérifié.
- [x] Checkpoint et état de mission mis à jour (`missions/iw-00-audit/`).
- [x] Périmètre : aucun fichier applicatif modifié (horodatages vérifiés).

## Security

- Aucun secret, credential, clé ou mot de passe lu, affiché ou copié dans les
  livrables. `.env` / `*.properties` absents du projet et non sollicités.
- Masquage appliqué dans les rapports : team IDs partiellement masqués
  (`33UUY9****`, `372V****`), email du certificat omis, UDID d'appareil absent
  des livrables (vérifié par grep). Bundle IDs conservés : nécessaires au
  diagnostic provisioning et non sensibles.

## Confidentiality

- [x] Aucune donnée métier réelle (fixtures synthétiques explicitées comme telles)
- [x] Aucune donnée personnelle réelle
- [x] Aucune adresse réelle
- [x] Aucun hostname/FQDN réel (API Open-Meteo citée sans URL complète de session)
- [x] Aucun port spécifique au site
- [x] Aucun secret/credential/clé
- [x] Aucun contenu `.env`
- [x] Aucun artefact PRIVATE inclus dans le zip
- [x] Exemples synthétiques/placeholders uniquement
- `CONFIDENTIALITY_REVIEW=PASS`

## Problems (blocages rencontrés, documentés)

1. **Aucun runtime watchOS installé** → aucune capture ni test watch sur
   simulateur possible ; UI watch documentée par lecture de code + validations
   physiques de la mission précédente (16/12).
2. **Mode sombre non capturable** sur le simulateur iOS 27.3 (argument de
   lancement et défaut global ignorés) ; atténué par vérification du code
   (couleurs sémantiques, aucun forçage côté iPhone).
3. **Pas d'automatisation GUI** (Simulator.app retiré d'Xcode 27 ; TCC refusant
   l'accessibilité) → écrans non atteignables par arguments de lancement non
   capturés (Historique, Réglages, Comparaison, export, live) — analysés par le
   code (06 §3.5).
4. **Tunnel Mac ↔ montre instable** (timeouts observés ce jour) — facteur
   ponctuel, pas cause du refus d'installation (05 §9 H3).

## Decisions

1. Archive zip **restreinte à la liste blanche** (règle permanente d'AGENTS.md
   prévalant sur la demande de zip complète) — écart documenté ci-dessus.
2. Pas de téléchargement de runtime watchOS sans autorisation (blocage documenté).
3. Pas de régénération XcodeGen (modifiait le pbxproj) : builds directs depuis
   l'xcodeproj existant, déjà à jour.
4. Pré-autorisation HealthKit sur simulateur par édition de la base HealthKit du
   simulateur (setup de test local, acceptable ; la feuille de permission réelle
   est capturée, ios-00).
5. Captures via arguments de lancement de démo de l'app (`--demo-screen`) —
   fonctionnalité existante, inerte sans argument.
6. Hypothèses du diagnostic Watch clairement séparées des causes confirmées
   (05 §9) ; le contournement devicectl est présenté comme tel, **pas** comme
   résolution.

## Risks (principaux, issus de l'audit)

1. **Clés `NSLocation*UsageDescription` absentes** alors que la localisation est
   demandée (README contradictoire) — risque de crash si la demande est
   déclenchée côté iOS (03 §4.4, 07 H1).
2. **Réglages non restaurés au redémarrage de l'app watch** : zones par défaut
   appliquées silencieusement → temps par zone / TRIMP potentiellement faux (03 §4.1).
3. **Profils d'équipe gratuite expirant le 22/12/2026** : réinstallations
   périodiques obligatoires tant qu'aucun compte payant (05).
4. Valeurs dérivées non qualifiées en UI (vitesse, cadence, « meilleur rythme
   fiable ») et zéros de la météo archive (04 §6).
5. Phase F non commitée : 20 fichiers modifiés + nouveaux composants sans
   commit — exposition au loss de travail (état git consigné dans 01).

## Next mission

Aucune. Les corrections identifiées (clés de localisation, restauration des
réglages watch, compte payant, etc.) nécessitent une directive explicite.

## Git summary

- Aucun commit créé, aucun push, aucun rebase/reset/clean (mandat lecture seule).
- HEAD inchangé : `ec3480d`. Working tree : seul ajout = livrables de l'audit
  (`project-management/`, `missions/iw-00-audit/`).

Mission work has stopped. No next mission was started.
