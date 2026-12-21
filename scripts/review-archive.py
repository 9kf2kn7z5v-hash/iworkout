#!/usr/bin/env python3
"""Générateur d'archive de revue iWorkout (liste blanche stricte).

L'archive ne contient que les fichiers du dossier de mission dont
l'extension est autorisée (rapports .md, checkpoints .json, captures
.png). Tout fichier interdit détecté dans le contenu final fait refuser
la génération. Les documents sont contrôlés : aucun identifiant non
masqué (team ID, UDID, préfixe de bundle, empreinte complète, e-mail,
chemin d'utilisateur, nom personnel, secret) n'est toléré.
Usage :
  python3 scripts/review-archive.py <dossier_mission> <zip_cible> <racine_archive>
Exemple :
  python3 scripts/review-archive.py project-management/stability/IW-STABILITY-01 \
      project-management/iWorkout-IW-STABILITY-01-review.zip stability/IW-STABILITY-01
"""

import os
import re
import sys
import zipfile

# Extensions autorisées dans l'archive (tout le reste est refusé).
ALLOWED_EXTENSIONS = {".md", ".json", ".png"}

# Motifs d'identifiants ou de secrets non masqués (refus si présents).
FORBIDDEN_PATTERNS = [
    ("team_id", re.compile(r"33UUY9GC43")),
    ("udid_appareil", re.compile(r"\b[0-9A-F]{10}-[0-9A-F]{16}\b")),
    ("prefixe_bundle", re.compile(r"fr\.belmokhtar")),
    ("empreinte_certificat_complete", re.compile(r"\b(?:[0-9A-F]{2}:){19}[0-9A-F]{2}\b")),
    ("uuid_complet", re.compile(r"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b")),
    ("adresse_electronique", re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")),
    ("nom_personnel", re.compile(r"\bMohamed\b|\bGrimm\b")),
    ("chemin_utilisateur", re.compile(r"/Users/[A-Za-z0-9_]+")),
    ("hostname_mac", re.compile(r"crista05")),
    ("marqueur_secret", re.compile(r"BEGIN (?:RSA |EC )?PRIVATE KEY|password\s*=|api[_-]?key\s*=")),
]


def collect_allowed_files(mission_dir):
    """Retourne la liste des fichiers du dossier de mission autorisés."""
    result = []
    for dirpath, _dirnames, filenames in os.walk(mission_dir):
        for filename in sorted(filenames):
            extension = os.path.splitext(filename)[1].lower()
            if extension in ALLOWED_EXTENSIONS:
                full_path = os.path.join(dirpath, filename)
                rel_path = os.path.relpath(full_path, mission_dir)
                result.append((full_path, rel_path))
    return result


def scan_text_for_forbidden(text, rel_path, violations):
    """Ajoute aux violations chaque motif interdit trouvé dans le texte."""
    for label, pattern in FORBIDDEN_PATTERNS:
        match = pattern.search(text)
        if match:
            line_number = text.count("\n", 0, match.start()) + 1
            violations.append("%s:%d : motif interdit %r (%s)" % (rel_path, line_number, match.group(0)[:40], label))


def check_documents(files, violations):
    """Contrôle le contenu des documents texte avant archivage."""
    for full_path, rel_path in files:
        extension = os.path.splitext(rel_path)[1].lower()
        if extension == ".png":
            continue
        try:
            with open(full_path, "r", encoding="utf-8") as handle:
                text = handle.read()
        except UnicodeDecodeError:
            violations.append("%s : fichier texte non UTF-8 (contenu non vérifiable)" % rel_path)
            continue
        scan_text_for_forbidden(text, rel_path, violations)


def build_archive(files, zip_path, root_label, violations):
    """Écrit l'archive puis re-contrôle son contenu final, motif par motif."""
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as archive:
        for _full_path, rel_path in files:
            arcname = "%s/%s" % (root_label, rel_path)
            archive.write(_full_path, arcname)
    with zipfile.ZipFile(zip_path, "r") as archive:
        for info in archive.infolist():
            if info.is_dir():
                continue
            extension = os.path.splitext(info.filename)[1].lower()
            if extension not in ALLOWED_EXTENSIONS:
                violations.append("archive : extension interdite %s" % info.filename)
                continue
            if extension == ".png":
                continue
            content = archive.read(info.filename).decode("utf-8", errors="replace")
            scan_text_for_forbidden(content, info.filename, violations)


def main():
    """Point d'entrée : contrôle, génération, re-contrôle, verdict unique."""
    exit_code = 0
    messages = []
    if len(sys.argv) != 4:
        exit_code = 2
        messages.append("Usage : review-archive.py <dossier_mission> <zip_cible> <racine_archive>")
    else:
        mission_dir = sys.argv[1]
        zip_path = sys.argv[2]
        root_label = sys.argv[3].strip("/")
        if not os.path.isdir(mission_dir):
            exit_code = 2
            messages.append("ERREUR : dossier de mission absent : %s" % mission_dir)
        else:
            files = collect_allowed_files(mission_dir)
            violations = []
            check_documents(files, violations)
            if violations:
                exit_code = 1
                messages.append("REFUS : contenu non conforme avant archivage :")
                messages.extend("  - " + item for item in violations)
            else:
                build_archive(files, zip_path, root_label, violations)
                if violations:
                    if os.path.exists(zip_path):
                        os.remove(zip_path)
                    exit_code = 1
                    messages.append("REFUS : contenu final de l'archive non conforme :")
                    messages.extend("  - " + item for item in violations)
                else:
                    messages.append("Archive générée : %s (%d fichiers)" % (zip_path, len(files)))
                    messages.append("CONFIDENTIALITY_REVIEW=PASS")
    for message in messages:
        print(message)
    sys.exit(exit_code)


if __name__ == "__main__":
    main()
