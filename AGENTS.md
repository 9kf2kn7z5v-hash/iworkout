# iWorkout : installer les deux apps

Guide pour les IA qui travaillent sur ce projet. À lire avant toute installation sur l'iPhone ou la montre de l'utilisateur. Mis à jour le 26 décembre 2026 ; en cas de désaccord avec un autre document du dépôt, celui-ci l'emporte.

## Installer

Depuis la racine du projet :

```bash
./scripts/deploy-devices.sh all
```

Cette commande compile les deux apps, vérifie les signatures, installe l'iPhone puis la montre par-dessus la version en place, garde une copie pour le renouvellement, et ouvre les deux apps.

| Besoin | Commande |
| --- | --- |
| Voir Xcode, les certificats et les appareils, sans rien changer | `./scripts/deploy-devices.sh check` |
| Compiler sans installer | `./scripts/deploy-devices.sh build` |
| Installer le dernier build, sans recompiler | `./scripts/deploy-devices.sh install` |
| Remettre seulement la montre, avec le dernier build | `./scripts/install-watch.sh` |
| Voir la date de fin de la signature | `/usr/bin/python3 scripts/renew-signature.py status` |
| Renouveler les trois apps sans attendre | `renew` (alias de `~/.zshrc`), ou `/usr/bin/python3 scripts/renew-signature.py renew --force` |
| Compiler et installer CookNote ou Grape | `/usr/bin/python3 scripts/renew-signature.py install CookNote` (ou `Grape`) |

`install` et `install-watch.sh` prennent ce qui se trouve dans `.deploy-derived`, y compris le build d'une autre session. En cas de doute, utiliser `all`.

## Avant d'installer

1. **Aucune séance en cours.** L'installation ferme l'app, et `deploy-devices.sh` ne fait pas cette vérification. Relever l'identifiant de la montre avec `xcrun devicectl list devices`, puis :

   ```bash
   xcrun devicectl device copy from --device <MONTRE> --domain-type appDataContainer --domain-identifier fr.belmokhtar.iworkout.watchapp --source "Library/Application Support/iWorkout/sessions/.in-progress.json" --destination "$(mktemp -d)/seance.json"
   ```

   - `error 7005` : aucune séance, on peut installer.
   - Fichier copié : séance en cours ou à récupérer, ne pas installer.
   - Autre erreur : on ne sait pas. Demander à l'utilisateur.

2. **Appareils prêts.** L'iPhone et la montre apparaissent comme `physical`, à l'état `available (paired)` ou `connected`. `connecting` : patienter, puis relancer la liste. La montre est déverrouillée et près de l'iPhone.
3. **Pas d'autre déploiement.** Le dossier `.deploy-lock` signale qu'une autre session travaille : attendre, ne pas le supprimer.

## Après l'installation

- La sortie se termine par « DÉPLOIEMENT TERMINÉ » et contient « Version installée gardée pour les renouvellements ».
- « Mise à jour sur place » est le cas normal. « Installation fraîche » veut dire que l'app était absente.
- Un avertissement au lancement n'annule pas l'installation : ouvrir l'app depuis son icône.
- Ne pas annoncer un succès sur la montre si seule l'installation sur l'iPhone a réussi.

## À ne jamais faire

- **Désinstaller une app**, même pour réparer une installation : ses données seraient perdues. `missions/iworkout-deploy/notes-reprise.md` contient encore une commande `uninstall` : ne pas la suivre.
- Installer avec `devicectl device install` seul ou avec ⌘R dans Xcode. Le renouvellement ne connaîtrait pas cette version et refuserait d'agir.
- Changer l'équipe, le certificat ou les identifiants des apps.
- Passer par le bouton « Installer » de l'app Watch : il échoue avec ce compte gratuit.
- Lancer `post-process-ios-app.py` : il n'est plus nécessaire.
- Réinstaller sans demander quand l'app a disparu d'un appareil : l'utilisateur l'a peut-être supprimée.

## La limite de 7 jours

Le compte Apple est gratuit : iOS et watchOS refusent d'ouvrir l'app 7 jours après la création de ses profils. Aucun code dans l'app ne peut l'éviter. `scripts/renew-signature.py` renouvelle donc la signature depuis le Mac et réinstalle la même version, sans recompiler. Il gère iWorkout, CookNote et Grape, chacune séparément.

- Une tâche macOS (`fr.belmokhtar.iworkout.signature`) lance ce contrôle toutes les heures. Elle agit quand il reste moins de 3 jours.
- Elle attend si une séance est en cours, si un appareil est injoignable, si l'app a été retirée ou si une version inconnue est installée.
- Journal : `~/Library/Logs/iWorkout-signature.log`. Version gardée : `~/Library/Application Support/iWorkout-signature`.
- `enable` et `disable` gèrent la tâche. Ne pas la désactiver sans l'accord de l'utilisateur.

**Quota Apple : 10 identifiants par période de 7 jours, pour toutes les apps du compte.** iWorkout en utilise 4, CookNote 2 et Grape 2. Une nouvelle extension, une nouvelle app ou des tests d'écran sur l'iPhone physique en consomment d'autres et peuvent bloquer le renouvellement. Lancer ces tests sur simulateur.

## Pannes connues

| Message | Que faire |
| --- | --- |
| `maximum App ID limit has been reached` | Quota atteint. Ne pas supprimer les profils présents sur le Mac : ils servent encore. Attendre, le script réessaie toutes les 4 heures. |
| `un autre build/déploiement est déjà en cours` | Attendre la fin de l'autre session. |
| `The device disconnected immediately after connecting` | Montre en veille ou trop loin : la réveiller, puis relancer. |
| `une autre version a été installée depuis` | Relancer `./scripts/deploy-devices.sh all`. |
| « Développeur non approuvé » sur l'iPhone | L'utilisateur doit ouvrir Réglages > Général > VPN et gestion des appareils. |
| L'app ne s'ouvre plus | Regarder `status`. Si la signature a expiré, relancer `all`, sans désinstaller. |

`project.yml` est la source du projet Xcode : `iWorkout.xcodeproj` est régénéré à chaque build, ne pas le modifier à la main.

Le certificat actuel expire le 15 décembre 2027.
