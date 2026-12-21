#!/usr/bin/python3
"""Post-traitement du build iOS : déplace le bundle watch embarqué dans
Watch/iWorkout.app puis re-signe l'app hôte.

L'app Watch sur l'iPhone ne détecte les compagnons que dans le dossier Watch/
avec l'extension .app (layout standard Apple, vérifié sur des bundles
fonctionnels) ; or xcodebuild 26+ exige l'embarquement dans PlugINS/ au build
(XcodeGen #1613). On garde donc l'emplacement de build et on déplace ici.
Le déplacement casse la signature de l'app hôte, qu'on restaure avec le
certificat de développement et les entitlements d'origine. Le profil de
provisioning du bundle watch est conservé (la montre l'exige pour
l'enregistrement lors d'une installation depuis l'app Watch).
Usage : python3 scripts/post-process-ios-app.py [chemin vers iWorkout.app]
"""

import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_APP = os.path.join(
    ROOT, ".deploy-derived", "Build", "Products", "Debug-iphoneos", "iWorkout.app"
)
IOS_ENT_PATH = os.path.join(ROOT, ".deploy-derived", "ios-entitlements.plist")


def run(args, binary=False):
    """Exécute une commande et lève une exception si elle échoue."""
    result = subprocess.run(args, capture_output=True)
    if result.returncode != 0:
        stderr = result.stderr.decode("utf-8", "replace")
        raise SystemExit("commande échouée: " + " ".join(args) + "\n" + stderr)
    if binary:
        return result.stdout
    return result.stdout.decode("utf-8", "replace")


def fetch_identity_hash(app_path):
    """Retourne l'empreinte SHA-1 du certificat ayant signé le bundle.

    Re-signer avec l'identité exacte d'Xcode (plutôt qu'un certificat
    « Apple Development » arbitraire) évite tout changement d'identité de
    signature, qui obligerait à re-confier le développeur sur l'iPhone.
    """
    fingerprint_script = os.path.join(ROOT, "scripts", "signing-fingerprint.py")
    output = run([sys.executable, fingerprint_script, app_path])
    for line in output.splitlines():
        if line.startswith("signing_cert_sha1="):
            return line.split("=", 1)[1].replace(":", "")
    raise SystemExit("empreinte de signature introuvable dans: " + app_path)


def fetch_entitlements(bundle_path, out_path):
    """Extrait les entitlements d'un bundle signé vers un fichier plist."""
    data = run(["codesign", "-d", "--entitlements", ":-", bundle_path], binary=True)
    with open(out_path, "wb") as handle:
        handle.write(data)


def main():
    if len(sys.argv) > 1:
        app_path = sys.argv[1]
    else:
        app_path = DEFAULT_APP
    old = os.path.join(app_path, "PlugINS", "iWorkout.app")
    watch_dir = os.path.join(app_path, "Watch")
    final = os.path.join(watch_dir, "iWorkout.app")
    message = ""

    # Déjà déplacé lors d'un passage précédent : rien à faire.
    if os.path.exists(final):
        message = "Bundle watch déjà en place"
    elif not os.path.exists(old):
        raise SystemExit("bundle watch introuvable: " + old)
    else:
        os.makedirs(watch_dir, exist_ok=True)
        os.rename(old, final)
        # Dossier PlugINS devenu vide : retiré pour un bundle propre.
        plugins_dir = os.path.join(app_path, "PlugINS")
        if os.path.isdir(plugins_dir) and os.listdir(plugins_dir) == []:
            os.rmdir(plugins_dir)

        # Signature de l'app hôte restaurée après le déplacement (le bundle
        # watch garde sa propre signature, valide pour la montre).
        fetch_entitlements(app_path, IOS_ENT_PATH)
        identity = fetch_identity_hash(app_path)
        run(["codesign", "--force", "--sign", identity, "--entitlements", IOS_ENT_PATH, app_path])
        run(["codesign", "--verify", "--deep", "--strict", app_path])
        message = "Bundle watch déplacé dans Watch/ + app re-signée"

    print(message)
    return None


main()
