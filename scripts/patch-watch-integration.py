#!/usr/bin/python3
"""Réapplique les ajustements de l'intégration watch au pbxproj généré par XcodeGen.

La cible watch est une application générique (type application) sur la plate-
forme watchOS : XcodeGen génère la phase « Embed Watch Content » sur la cible
iOS, mais avec le dossier legacy Watch/ (dstSubfolderSpec 16). Depuis Xcode 16,
le bundle doit être dans PlugIns/ (spec 13), sinon l'installation sur appareil
échoue (cf. XcodeGen #1613). Il corrige aussi le nom de la référence produit
(iWorkoutWatchApp.app -> iWorkout.app) et redirige les MacroExpansion du
scheme vers l'app (et non le framework).
Usage : python3 scripts/patch-watch-integration.py   (depuis la racine du projet)
"""

import os
import re
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PBXPROJ = os.path.join(ROOT, "iWorkout.xcodeproj", "project.pbxproj")
SCHEME_WATCH = os.path.join(
    ROOT, "iWorkout.xcodeproj", "xcshareddata", "xcschemes", "iWorkout-Watch.xcscheme"
)


def read_file(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def write_file(path, text):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def fix_watch_product(text):
    """Aligne le nom de la référence produit sur PRODUCT_NAME (iWorkout.app)."""
    return text.replace("iWorkoutWatchApp.app", "iWorkout.app")


def fix_embed_phase(text):
    """Déplace l'embarquement du bundle watch de Watch/ (legacy) vers PlugIns/."""
    match = re.search(
        r"(\w{24} /\* Embed Watch Content \*/ = \{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n)(.*?\n\t\t\};)",
        text,
        re.S,
    )
    if match is None:
        raise SystemExit("phase Embed Watch Content introuvable")
    header, body = match.group(1), match.group(2)
    new_body = body.replace('dstPath = "$(CONTENTS_FOLDER_PATH)/Watch";', 'dstPath = "";')
    new_body = new_body.replace("dstSubfolderSpec = 16;", "dstSubfolderSpec = 13;")
    if new_body == body:
        return text
    return text[:match.start()] + header + new_body + text[match.end():]


def find_target_id(text, name):
    """Retourne l'UUID de la cible native nommée dans le pbxproj."""
    pattern = re.compile(
        r"(\w{24}) /\* " + re.escape(name) + r" \*/ = \{\n\t\t\tisa = PBXNativeTarget;"
    )
    match = pattern.search(text)
    if match is None:
        raise SystemExit("cible native introuvable: " + name)
    return match.group(1)


def fix_watch_scheme(text, app_id):
    """Redirige les MacroExpansion du scheme watch vers l'app (et non le framework).

    XcodeGen pointe les actions Test/Launch/Profile vers iWorkoutShared.framework,
    ce qui provoque « mismatched platform » au ⌘R ; seule la référence produit
    (iWorkout.app) est exécutable sur la montre.
    """
    pattern = re.compile(
        r'(<MacroExpansion>\s*\n\s*<BuildableReference\s*\n'
        r'\s*BuildableIdentifier = "primary"\s*\n'
        r'\s*BlueprintIdentifier = ")\w{24}("\s*\n'
        r'\s*BuildableName = ")iWorkoutShared(?:_watchOS)?\.framework("\s*\n'
        r'\s*BlueprintName = ")iWorkoutShared_watchOS(")'
    )
    repl = r"\g<1>" + app_id + r"\g<2>iWorkout.app\g<3>iWorkoutWatchApp\g<4>"
    new_text, _ = pattern.subn(repl, text)
    # Vérification finale : chaque MacroExpansion doit pointer l'app.
    blocks = re.findall(r"<MacroExpansion>.*?</MacroExpansion>", new_text, re.S)
    for block in blocks:
        if 'BuildableName = "iWorkout.app"' not in block:
            raise SystemExit("scheme watch : un MacroExpansion ne pointe pas l'app")
    return new_text


def main():
    text = read_file(PBXPROJ)
    text = fix_watch_product(text)
    text = fix_embed_phase(text)
    write_file(PBXPROJ, text)

    # Le scheme est régénéré par XcodeGen à chaque generate : on le corrige ici.
    # Une nouvelle tentative évite d'attraper un fichier en cours de réécriture
    # (Xcode GUI ouvert peut ressaisir le scheme pendant la génération).
    app_id = find_target_id(text, "iWorkoutWatchApp")
    scheme_text = None
    dernier_bloc = ""
    for tentative in range(3):
        raw = read_file(SCHEME_WATCH)
        try:
            scheme_text = fix_watch_scheme(raw, app_id)
            break
        except SystemExit:
            blocs = re.findall(r"<MacroExpansion>.*?</MacroExpansion>", raw, re.S)
            dernier_bloc = blocs[0] if blocs else "(aucun bloc MacroExpansion)"
            if tentative == 2:
                print("Bloc incriminé :", file=sys.stderr)
                print(dernier_bloc, file=sys.stderr)
                raise
            time.sleep(1.0)
    write_file(SCHEME_WATCH, scheme_text)
    print("Patch watch appliqué")


main()
