#!/usr/bin/env python3
"""Renouvelle la signature d'iWorkout, CookNote et Grab avant ses 7 jours.

Un compte Apple gratuit signe pour 7 jours. Ce script reprend la dernière version
installée, sans la recompiler, lui donne de nouveaux profils et la réinstalle
par-dessus l'ancienne : les données restent en place.

  renew-signature.py status            affiche les dates de fin
  renew-signature.py renew [app…]      renouvelle s'il reste moins de 3 jours
      --force        renouvelle même s'il reste plus de 3 jours
      --no-install   s'arrête avant l'installation
  renew-signature.py install CookNote|Grab   compile, installe et garde la version
  renew-signature.py save [iphone|montre]     garde l'iWorkout installé (appelé par deploy-devices.sh)
  renew-signature.py enable | disable  contrôle automatique toutes les heures
"""

import contextlib
import datetime as dt
import hashlib
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOME = Path.home()
BASE = HOME / "Library/Application Support/iWorkout-signature"
STATE = BASE / "state.json"
ASIDE = BASE / "profils-de-cote"
PROFILES = HOME / "Library/Developer/Xcode/UserData/Provisioning Profiles"
LOCK = ROOT / ".deploy-lock"
PRODUCTS = ROOT / ".deploy-derived/Build/Products"
LABEL = "fr.belmokhtar.iworkout.signature"
AGENT = HOME / "Library/LaunchAgents" / (LABEL + ".plist")
LOG = HOME / "Library/Logs/iWorkout-signature.log"
APP = "fr.belmokhtar.iworkout"
SNAPSHOT = "Library/Application Support/iWorkout/sessions/.in-progress.json"  # SessionSnapshotStore
NOT_FOUND = "error 7005"
# Copie gardée : (appareil, identifiant, nom du bundle)
DEVICES = {
    "iphone": ("iPhone", APP, "iWorkout.app"),
    "montre": ("appleWatch", APP + ".watchapp", "iWorkout.app"),
    "cooknote": ("iPhone", "fr.belmokhtar.cooknote", "CookNote.app"),
    "grab": ("iPhone", "fr.belmokhtar.grape", "Grab.app"),  # identifiant d'avant le changement de nom, à garder
}
# Ce qui se renouvelle ensemble. La première copie contient tous les profils du groupe.
# iWorkout passe d'abord : le quota d'identifiants est commun aux trois apps.
GROUPS = {"iWorkout": ("iphone", "montre"), "CookNote": ("cooknote",), "Grab": ("grab",)}
WORKOUT_PRODUCTS = {"iphone": "Release-iphoneos/iWorkout.app", "montre": "Release-watchos/iWorkout.app"}
DAY = 86400
RENEW_BELOW = 3 * DAY
WARN_BELOW = 1.5 * DAY
RETRY_PROFILES = 4 * 3600


class Postponed(Exception):
    """Rien n'a été abîmé : on réessaiera au prochain passage."""


def say(text):
    print(time.strftime("%d/%m %H:%M:%S"), text, flush=True)


def run(*args, timeout=300, **kw):
    try:
        return subprocess.run([str(a) for a in args], capture_output=True, text=True, timeout=timeout, **kw)
    except subprocess.TimeoutExpired:
        raise Postponed(f"{Path(str(args[0])).name} ne répond pas")


def kept_app(name):
    return BASE / name / DEVICES[name][2]


def load_state():
    return json.loads(STATE.read_text()) if STATE.exists() else {}


def save_state(state):
    BASE.mkdir(parents=True, exist_ok=True)
    temp = STATE.with_suffix(".tmp")
    temp.write_text(json.dumps(state, indent=2))
    os.replace(temp, STATE)


def notify(state, text):
    """Au plus une notification par jour pour un même message."""
    say(text)
    if state.get("notified", {}).get(text, 0) > time.time() - DAY:
        return
    recent = {t: at for t, at in state.get("notified", {}).items() if at > time.time() - DAY}
    state["notified"] = {**recent, text: time.time()}
    save_state(state)
    run("osascript", "-e", "on run argv", "-e",
        'display notification (item 1 of argv) with title "Signature des apps"', "-e", "end run", text)


# MARK: - Profils

def read_profile(path):
    result = subprocess.run(["security", "cms", "-D", "-i", str(path)], capture_output=True)
    profile = plistlib.loads(result.stdout)
    # plistlib rend une date UTC sans fuseau.
    profile["expiry"] = profile["ExpirationDate"].replace(tzinfo=dt.timezone.utc).timestamp()
    profile["app"] = profile["Entitlements"]["application-identifier"].split(".", 1)[1]
    return profile


def bundles(app):
    """Les bundles qui portent un profil, du plus profond au plus haut."""
    found = [p.parent for p in app.rglob("embedded.mobileprovision")]
    return sorted(found, key=lambda p: -len(p.parts))


def expiry(app):
    dates = [read_profile(b / "embedded.mobileprovision")["expiry"] for b in bundles(app)]
    if not dates:
        raise Postponed(f"aucun profil dans {app}")
    return min(dates)


def entitlements(bundle):
    out = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", str(bundle)], capture_output=True).stdout
    return plistlib.loads(out)


def signer(bundle):
    """SHA-1 du certificat qui a signé : le garder évite une nouvelle « confiance » sur l'iPhone."""
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run(["codesign", "-d", f"--extract-certificates={folder}/c", str(bundle)], capture_output=True)
        return hashlib.sha1(Path(folder, "c0").read_bytes()).hexdigest().upper()


def local_profiles(app_id):
    found = []
    for path in PROFILES.glob("*.mobileprovision"):
        try:
            profile = read_profile(path)
        except Exception:
            continue
        if profile["app"] == app_id:
            found.append((profile["expiry"], path))
    return sorted(found, reverse=True)


def restore_aside():
    """Remet les profils écartés, y compris après un arrêt brutal du passage précédent."""
    if ASIDE.exists():
        for path in ASIDE.glob("*.mobileprovision"):
            if (PROFILES / path.name).exists():
                path.unlink()
            else:
                shutil.move(path, PROFILES / path.name)


def request_profile(app_id, rights, team):
    """Fait délivrer un profil neuf par Xcode, avec un mini-projet au même identifiant.

    Xcode réutilise un profil tant qu'il est valable : on l'écarte le temps de la demande.
    En cas de refus (quota de 10 identifiants par 7 jours), il est remis à sa place.
    """
    ASIDE.mkdir(parents=True, exist_ok=True)
    rights = {k: v for k, v in rights.items()
              if k not in ("application-identifier", "get-task-allow", "com.apple.developer.team-identifier")}
    before = max((e for e, _ in local_profiles(app_id)), default=0)
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        (folder / "main.swift").write_text('print("profil")\n')
        (folder / "project.json").write_text(json.dumps({
            "name": "Profil", "options": {"deploymentTarget": {"iOS": "17.0"}},
            "targets": {"Profil": {
                "type": "application", "platform": "iOS", "sources": ["main.swift"],
                "entitlements": {"path": "Profil.entitlements", "properties": rights},
                "settings": {"PRODUCT_BUNDLE_IDENTIFIER": app_id, "DEVELOPMENT_TEAM": team,
                             "CODE_SIGN_STYLE": "Automatic", "GENERATE_INFOPLIST_FILE": "YES", "SWIFT_VERSION": "5.0"}}},
            "schemes": {"Profil": {"build": {"targets": {"Profil": "all"}}}}}))
        made = run("xcodegen", "generate", "--spec", folder / "project.json")
        if made.returncode:
            raise Postponed("xcodegen a échoué : " + made.stderr.strip())
        try:
            for _, path in local_profiles(app_id):
                shutil.move(path, ASIDE / path.name)
            built = run("xcodebuild", "-project", folder / "Profil.xcodeproj", "-scheme", "Profil",
                        "-destination", "generic/platform=iOS", "-derivedDataPath", folder / "dd",
                        "-allowProvisioningUpdates", "build")
        finally:
            fresh = local_profiles(app_id)
            if fresh and fresh[0][0] > before:
                for path in ASIDE.glob("*.mobileprovision"):
                    path.unlink()
            else:
                restore_aside()
    if fresh and fresh[0][0] > before:
        say(f"Nouveau profil pour {app_id}.")
        return
    reasons = {line.split("error: ", 1)[1] for line in built.stdout.splitlines() if "error: " in line}
    say(f"Pas de nouveau profil pour {app_id} : {' / '.join(sorted(reasons)) or 'Xcode a rendu le même'}")


# MARK: - Signature

def resign(source, target):
    """Copie l'app et la signe avec les profils les plus récents. Le code n'est pas modifié."""
    certificate = signer(source)
    shutil.copytree(source, target, symlinks=True)
    for bundle in bundles(target):
        rights = entitlements(bundle)
        app_id = rights["application-identifier"].split(".", 1)[1]
        current = read_profile(bundle / "embedded.mobileprovision")["expiry"]
        candidates = local_profiles(app_id)
        if candidates and candidates[0][0] > current:
            profile = read_profile(candidates[0][1])
            known = {hashlib.sha1(c).hexdigest().upper() for c in profile["DeveloperCertificates"]}
            if certificate not in known:
                raise Postponed("le certificat a changé : réinstaller depuis le Mac")
            missing = set(rights) - set(profile["Entitlements"])
            if missing:
                raise Postponed(f"droits absents du nouveau profil : {', '.join(sorted(missing))}")
            shutil.copyfile(candidates[0][1], bundle / "embedded.mobileprovision")
        # Les bibliothèques déjà signées restent telles quelles ; l'app imbriquée l'a été au tour d'avant.
        signed = run("codesign", "--force", "--sign", certificate, "--timestamp=none",
                     "--preserve-metadata=identifier,entitlements,flags", bundle)
        if signed.returncode:
            raise Postponed("signature refusée : " + signed.stderr.strip())
        if entitlements(bundle) != rights:
            raise Postponed(f"les droits de {bundle.name} ont changé pendant la signature")
    checked = run("codesign", "--verify", "--deep", "--strict", target)
    if checked.returncode:
        raise Postponed("signature invalide : " + checked.stderr.strip())


# MARK: - Appareils

def devicectl(*args, timeout=90):
    with tempfile.TemporaryDirectory() as folder:
        out = Path(folder, "out.json")
        result = run("xcrun", "devicectl", *args, "--json-output", out, timeout=timeout)
        if result.returncode or not out.exists():
            lines = (result.stderr or result.stdout).strip().splitlines()
            raise Postponed(lines[0] if lines else "devicectl a échoué")
        return json.loads(out.read_text())["result"]


def find_device(kind):
    for device in devicectl("list", "devices")["devices"]:
        hardware = device["properties"].get("hardware", {})
        paired = device["properties"].get("connection", {}).get("pairingState") == "paired"
        if hardware.get("deviceType") == kind and hardware.get("fidelity") == "physical" and paired:
            return device["identifier"]
    raise Postponed(f"{kind} introuvable")


def installed_url(device, bundle_id):
    """Ce chemin change à chaque installation : il dit si quelqu'un d'autre a installé depuis."""
    apps = devicectl("device", "info", "apps", "--device", device, "--bundle-id", bundle_id)["apps"]
    return apps[0]["url"] if apps else None


def check_no_session(watch):
    """Installer ferme l'app : jamais pendant une séance, ni si la montre ne permet pas de le savoir."""
    with tempfile.TemporaryDirectory() as folder:
        result = run("xcrun", "devicectl", "device", "copy", "from", "--device", watch,
                     "--domain-type", "appDataContainer", "--domain-identifier", APP + ".watchapp",
                     "--source", SNAPSHOT, "--destination", Path(folder, "seance.json"), timeout=90)
    if result.returncode == 0:
        raise Postponed("séance en cours ou à récupérer sur la montre")
    if NOT_FOUND not in result.stderr + result.stdout:
        raise Postponed("montre injoignable, impossible de savoir si une séance est en cours")


def check_closed(device, name):
    """Évite de fermer CookNote ou Grab sous les doigts de l'utilisateur."""
    running = json.dumps(devicectl("device", "info", "processes", "--device", device))
    if f"/{DEVICES[name][2]}/" in running.replace("\\/", "/"):
        raise Postponed("app ouverte sur l'iPhone")


# MARK: - Commandes

def keep(source, name):
    """Remplace la copie gardée sans jamais laisser une copie à moitié écrite."""
    target, fresh = kept_app(name), BASE / name / "nouvelle.app"
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.rmtree(fresh, ignore_errors=True)
    shutil.copytree(source, fresh, symlinks=True)
    shutil.rmtree(target, ignore_errors=True)
    fresh.rename(target)


def command_save():
    state = load_state()
    for name in GROUPS["iWorkout"]:
        if len(sys.argv) > 2 and name not in sys.argv[2:]:
            continue
        kind, bundle_id, _ = DEVICES[name]
        url = installed_url(find_device(kind), bundle_id)
        if not url:
            raise Postponed(f"app absente : {name}")
        keep(PRODUCTS / WORKOUT_PRODUCTS[name], name)
        state[name] = {"url": url}
        save_state(state)
    say("Version installée gardée pour les renouvellements.")
    command_status()


def command_install():
    """Compile CookNote ou Grab, l'installe par-dessus l'app en place et garde la version."""
    group = sys.argv[2] if len(sys.argv) > 2 else ""
    if group not in ("CookNote", "Grab"):
        raise Postponed("préciser CookNote ou Grab (iWorkout : scripts/deploy-devices.sh all)")
    name = GROUPS[group][0]
    project = ROOT.parent / group
    with lock(), tempfile.TemporaryDirectory() as folder:
        # Toujours un dossier neuf : ce qui est installé correspond aux sources actuelles.
        built = run("xcodebuild", "-project", project / f"{group}.xcodeproj", "-scheme", group,
                    "-configuration", "Release", "-destination", "generic/platform=iOS",
                    "-derivedDataPath", folder, "-allowProvisioningUpdates", "build", timeout=900)
        if built.returncode:
            errors = [line for line in built.stdout.splitlines() if "error:" in line]
            raise Postponed("compilation échouée\n" + "\n".join(errors[:10]))
        app = Path(folder, "Build/Products/Release-iphoneos", DEVICES[name][2])
        install(name, app, find_device(DEVICES[name][0]), load_state())
    say(f"{group} : installée.")
    command_status()


def command_status():
    for group, names in GROUPS.items():
        for name in names:
            label = group if len(names) == 1 else f"{group} ({name})"
            if kept_app(name).exists():
                end = expiry(kept_app(name))
                say(f"{label} : utilisable jusqu'au {time.strftime('%d/%m/%Y %H:%M', time.localtime(end))}"
                    f" ({(end - time.time()) / DAY:.1f} jours)")
            else:
                say(f"{label} : aucune version gardée")
    say("Contrôle automatique : " + ("activé" if AGENT.exists() else "désactivé"))


def install(name, app, device, state):
    devicectl("device", "install", "app", "--device", device, "--timeout", "240", app, timeout=300)
    url = installed_url(device, DEVICES[name][1])
    keep(app, name)
    state[name] = {"url": url}
    save_state(state)


def renew(group, state, force, installs):
    kept = {name: kept_app(name) for name in GROUPS[group]}
    if not all(app.exists() for app in kept.values()):
        raise Postponed("aucune version gardée, la réinstaller depuis le Mac")
    ends = {name: expiry(app) for name, app in kept.items()}
    if not force and min(ends.values()) - time.time() > RENEW_BELOW:
        return
    if min(ends.values()) - time.time() > 5 * DAY:
        say(f"{group} : déjà à jour.")
        return

    asked = state.setdefault("asked", {})
    if force or asked.get(group, 0) < time.time() - RETRY_PROFILES:
        asked[group] = time.time()
        save_state(state)
        for bundle in bundles(next(iter(kept.values()))):
            rights = entitlements(bundle)
            app_id = rights["application-identifier"].split(".", 1)[1]
            known = local_profiles(app_id)
            if not known or known[0][0] - time.time() < 5 * DAY:
                request_profile(app_id, rights, rights["com.apple.developer.team-identifier"])

    with tempfile.TemporaryDirectory() as folder:
        ready = {}
        for name, app in kept.items():
            target = Path(folder, name, app.name)
            target.parent.mkdir()
            resign(app, target)
            gain = expiry(target) - ends[name]
            say(f"{name} : signée, {gain / DAY:.1f} jours gagnés.")
            if gain > DAY / 2:
                ready[name] = target
        if not installs:
            return
        if not ready:
            raise Postponed("pas encore de nouveau profil")
        devices = {name: find_device(DEVICES[name][0]) for name in kept}
        for name in ready:
            url = installed_url(devices[name], DEVICES[name][1])
            if url is None:
                raise Postponed(f"app retirée ({name}) : elle n'est pas remise d'office")
            if url != state.get(name, {}).get("url"):
                raise Postponed("une autre version a été installée depuis, la réinstaller depuis le Mac")
        # L'iPhone d'abord, la montre ensuite. Une montre manquée est reprise au passage suivant.
        for name, app in ready.items():
            if group == "iWorkout":
                check_no_session(devices["montre"])
            elif not force and min(ends.values()) - time.time() > WARN_BELOW:
                check_closed(devices[name], name)
            install(name, app, devices[name], state)
            say(f"{name} : renouvelée.")


class Busy(Postponed):
    """Une autre installation est en cours."""


@contextlib.contextmanager
def lock():
    """Verrou partagé avec deploy-devices.sh, repris après 2 h comme là-bas (Mac éteint en plein passage)."""
    try:
        LOCK.mkdir()
    except FileExistsError:
        if time.time() - LOCK.stat().st_mtime < 7200:
            raise Busy("un déploiement est en cours")
        say("Verrou abandonné depuis plus de 2 h : repris.")
    try:
        (LOCK / "info.txt").write_text(f"pid={os.getpid()}\nsignature\n")
        restore_aside()
        yield
    finally:
        shutil.rmtree(LOCK, ignore_errors=True)


def command_renew():
    state, code = load_state(), 0
    wanted = [a for a in sys.argv[2:] if not a.startswith("--")] or list(GROUPS)
    if set(wanted) - set(GROUPS):
        raise Postponed("apps connues : " + ", ".join(GROUPS))
    with lock():
        for group in wanted:
            try:
                renew(group, state, "--force" in sys.argv, "--no-install" not in sys.argv)
            except Exception as reason:  # un problème sur une app ne doit pas bloquer les autres
                code = 1
                try:
                    left = min(expiry(kept_app(n)) for n in GROUPS[group]) - time.time()
                except Exception:
                    left = 0
                if left < WARN_BELOW:
                    notify(state, f"{group}, signature à renouveler : {reason}")
                else:
                    say(f"{group}, remis : {reason}")
    if "--force" in sys.argv:
        command_status()
    return code


def command_enable():
    AGENT.write_bytes(plistlib.dumps({
        "Label": LABEL,
        "ProgramArguments": ["/usr/bin/python3", str(Path(__file__).resolve()), "renew"],
        "EnvironmentVariables": {"PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"},
        "StartInterval": 3600, "RunAtLoad": True, "ProcessType": "Background",
        "StandardOutPath": str(LOG), "StandardErrorPath": str(LOG)}))
    domain = f"gui/{os.getuid()}"
    run("launchctl", "bootout", f"{domain}/{LABEL}")
    result = run("launchctl", "bootstrap", domain, AGENT)
    say("Contrôle automatique activé." if result.returncode == 0 else "Échec : " + result.stderr.strip())
    return result.returncode


def command_disable():
    run("launchctl", "bootout", f"gui/{os.getuid()}/{LABEL}")
    AGENT.unlink(missing_ok=True)
    say("Contrôle automatique désactivé.")


def main():
    commands = {"renew": command_renew, "install": command_install, "save": command_save,
                "status": command_status, "enable": command_enable, "disable": command_disable}
    command = commands.get(sys.argv[1] if len(sys.argv) > 1 else "")
    if command is None:
        print(__doc__)
        return 2
    try:
        return command() or 0
    except Busy as reason:
        say(f"Passage remis : {reason}.")
        return 0 if command is command_renew else 1
    except Postponed as reason:
        say(f"Impossible : {reason}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
