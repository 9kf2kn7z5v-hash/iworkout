#!/usr/bin/env python3
"""Extraction de l'empreinte de signature d'un bundle d'app iOS/watchOS.

Identifiants stables comparés entre deux builds par deploy-devices.sh :
certificat de signature (SHA-1 + série), Team ID, CDHash, bundle ID et
profil de provisioning embarqué. Le certificat est lu dans la signature
code du binaire principal (blob PKCS#7), pas dans le profil (qui peut
en contenir plusieurs).
Usage : python3 scripts/signing-fingerprint.py /chemin/vers/App.app
"""

import os
import plistlib
import re
import struct
import subprocess
import sys

MH_MAGIC_64 = 0xFEEDFACF
LC_CODE_SIGNATURE = 0x1D
CPU_TYPE_ARM64 = 0x0100000C
# OID pkcs7-signedData, précédé d'un SEQUENCE (longueur définie ou indéfinie).
PKCS7_OID = b"\x06\x09\x2a\x86\x48\x86\xf7\x0d\x01\x07\x02"


def fetch_file_bytes(path):
    """Lit un fichier et retourne ses octets."""
    with open(path, "rb") as handle:
        return handle.read()


def run_command(args, input_bytes=None):
    """Exécute une commande et retourne sa sortie standard (texte)."""
    result = subprocess.run(args, input=input_bytes, capture_output=True)
    return result.stdout.decode("utf-8", "replace")


def codesign_blob_of_macho(macho):
    """Retourne le blob de signature code d'un Mach-O 64-bit, ou None."""
    magic = struct.unpack_from("<I", macho, 0)[0]
    if magic != MH_MAGIC_64:
        return None
    ncmds = struct.unpack_from("<I", macho, 16)[0]
    cursor = 32
    blob = None
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", macho, cursor)
        if cmd == LC_CODE_SIGNATURE:
            data_off = struct.unpack_from("<I", macho, cursor + 8)[0]
            data_size = struct.unpack_from("<I", macho, cursor + 12)[0]
            blob = macho[data_off:data_off + data_size]
        cursor += size
    return blob


def find_codesign_blob(executable_path):
    """Retourne le blob de signature d'un exécutable thin ou fat (slice arm64)."""
    data = fetch_file_bytes(executable_path)
    raw_magic = data[:4]
    slices = []
    if raw_magic in (b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"):
        # Les champs du fat header sont big-endian dans les deux variantes.
        endian = ">" if raw_magic == b"\xca\xfe\xba\xbe" else "<"
        count = struct.unpack_from(endian + "I", data, 4)[0]
        for index in range(count):
            base = 8 + index * 20
            cputype = struct.unpack_from(endian + "I", data, base)[0]
            offset = struct.unpack_from(endian + "I", data, base + 8)[0]
            size = struct.unpack_from(endian + "I", data, base + 12)[0]
            if cputype == CPU_TYPE_ARM64:
                slices.append(data[offset:offset + size])
    elif struct.unpack_from("<I", data, 0)[0] == MH_MAGIC_64:
        slices.append(data)
    blob = None
    for slice_data in slices:
        blob = codesign_blob_of_macho(slice_data)
        if blob is not None:
            break
    return blob


def tlv_content_start(data, pos):
    """Depasse le tag (multi-octets possible) et retourne l'indice de l'octet de longueur."""
    cursor = pos + 1
    if data[pos] & 0x1F == 0x1F:
        while data[cursor] & 0x80:
            cursor += 1
    return cursor


def tlv_definite_end(data, pos):
    """Retourne la fin du TLV si longueur définie, sinon None (longueur indéfinie)."""
    length_pos = tlv_content_start(data, pos)
    length_byte = data[length_pos]
    if length_byte < 0x80:
        return length_pos + 1 + length_byte
    if length_byte == 0x80:
        return None
    count = length_byte & 0x7F
    length = int.from_bytes(data[length_pos + 1:length_pos + 1 + count], "big")
    return length_pos + 1 + count + length


def extract_cms_blob(signature):
    """Retrouve le blob PKCS#7 signé dans la région de signature, ou None.

    Gère les deux layouts observés : superblob classique (longueur définie)
    et layout Xcode 26+ (SEQUENCE en longueur BER indéfinie, terminé par 00 00).
    """
    cursor = 0
    blob = None
    while True:
        oid_pos = signature.find(PKCS7_OID, cursor)
        if oid_pos == -1:
            break
        seq_pos = oid_pos - 2
        if signature[seq_pos:seq_pos + 2] == b"\x30\x82":
            length = int.from_bytes(signature[seq_pos + 2:seq_pos + 4], "big")
            blob = signature[seq_pos:seq_pos + 4 + length]
            break
        if signature[seq_pos:seq_pos + 2] == b"\x30\x80":
            depth = 0
            scan = seq_pos
            end = None
            while scan < len(signature):
                tag = signature[scan]
                if tag == 0x00:
                    depth -= 1
                    scan += 2
                    if depth <= 0:
                        end = scan
                        break
                    continue
                definite_end = tlv_definite_end(signature, scan)
                if definite_end is None:
                    depth += 1
                    scan = tlv_content_start(signature, scan) + 1
                else:
                    scan = definite_end
            if end is not None:
                blob = signature[seq_pos:end]
                break
        cursor = oid_pos + 1
    return blob


def list_certificate_ranges(cms):
    """Retourne les plages [début, fin) des certificats DER du champ « certificates »."""
    output = run_command(["openssl", "asn1parse", "-inform", "DER"], input_bytes=cms)
    line_re = re.compile(r"^\s*(\d+):d=(\d+)\s+hl=\s*(\d+) l=\s*(\d+|inf)\s+cons:\s+(.*)$")
    entries = []
    for line in output.splitlines():
        match = line_re.match(line)
        if match is None:
            continue
        offset = int(match.group(1))
        depth = int(match.group(2))
        header = int(match.group(3))
        length_text = match.group(4)
        kind = match.group(5).strip()
        if length_text == "inf":
            continue
        entries.append((offset, depth, header, int(length_text), kind))
    cert_set_end = None
    for offset, depth, header, length, kind in entries:
        if depth == 3 and kind.startswith("cont [ 0 ]"):
            cert_set_end = offset + header + length
            break
    if cert_set_end is None:
        return []
    ranges = []
    for offset, depth, header, length, kind in entries:
        if depth == 4 and kind == "SEQUENCE" and offset + header + length <= cert_set_end:
            ranges.append((offset, offset + header + length))
    return ranges


def describe_certificate(der):
    """Retourne (série, sujet, expiration, SHA-1) d'un certificat DER."""
    output = run_command(
        ["openssl", "x509", "-inform", "DER", "-noout", "-serial", "-subject",
         "-enddate", "-fingerprint", "-sha1"],
        input_bytes=der,
    )
    values = {"serial": "", "subject": "", "not_after": "", "sha1": ""}
    for line in output.splitlines():
        if line.startswith("serial="):
            values["serial"] = line.split("=", 1)[1]
        elif line.startswith("subject="):
            values["subject"] = line.split("=", 1)[1]
        elif line.startswith("notAfter="):
            values["not_after"] = line.split("=", 1)[1]
        elif line.startswith("sha1 Fingerprint="):
            values["sha1"] = line.split("=", 1)[1]
    return values


def pick_signing_certificate(certificates):
    """Retourne le certificat de développement (feuille), pas les CA Apple."""
    chosen = None
    for cert in certificates:
        if "Apple Development" in cert["subject"]:
            chosen = cert
            break
    if chosen is None and len(certificates) > 0:
        chosen = certificates[-1]
    return chosen


def fetch_embedded_profile(bundle_path):
    """Retourne le dictionnaire du profil embarqué, ou {} s'il est absent."""
    profile_path = os.path.join(bundle_path, "embedded.mobileprovision")
    info = {}
    if os.path.exists(profile_path):
        result = subprocess.run(
            ["security", "cms", "-D", "-i", profile_path], capture_output=True)
        try:
            info = plistlib.loads(result.stdout)
        except Exception:
            info = {}
    return info


def fetch_codesign_fields(bundle_path):
    """Retourne (team_id, cdhash) lus via codesign -dvvv (sortie sur stderr)."""
    result = subprocess.run(["codesign", "-dvvv", bundle_path], capture_output=True)
    text = result.stderr.decode("utf-8", "replace")
    team_id = ""
    cdhash = ""
    for line in text.splitlines():
        if line.startswith("TeamIdentifier="):
            team_id = line.split("=", 1)[1]
        elif line.startswith("CDHash="):
            cdhash = line.split("=", 1)[1]
    return (team_id, cdhash)


def main():
    if len(sys.argv) < 2:
        print("usage: signing-fingerprint.py <App.app>", file=sys.stderr)
        code = 2
    else:
        bundle_path = sys.argv[1]
        lines = []
        info_plist = os.path.join(bundle_path, "Info.plist")
        bundle_info = {}
        if os.path.exists(info_plist):
            bundle_info = plistlib.loads(fetch_file_bytes(info_plist))
        team_id, cdhash = fetch_codesign_fields(bundle_path)
        lines.append("bundle_id=" + str(bundle_info.get("CFBundleIdentifier", "")))
        lines.append("version=" + str(bundle_info.get("CFBundleShortVersionString", "")))
        lines.append("build=" + str(bundle_info.get("CFBundleVersion", "")))
        lines.append("team_id=" + team_id)
        lines.append("cdhash=" + cdhash)
        executable = bundle_info.get("CFBundleExecutable", "")
        certificates = []
        if executable:
            blob = find_codesign_blob(os.path.join(bundle_path, executable))
            if blob is not None:
                cms = extract_cms_blob(blob)
                if cms is not None:
                    for start, end in list_certificate_ranges(cms):
                        certificates.append(describe_certificate(cms[start:end]))
        signing_cert = pick_signing_certificate(certificates)
        if signing_cert is not None:
            lines.append("signing_cert_sha1=" + signing_cert["sha1"])
            lines.append("signing_cert_serial=" + signing_cert["serial"])
            lines.append("signing_cert_not_after=" + signing_cert["not_after"])
        else:
            lines.append("signing_cert_sha1=")
            lines.append("signing_cert_serial=")
            lines.append("signing_cert_not_after=")
        profile = fetch_embedded_profile(bundle_path)
        entitlements = profile.get("Entitlements", {})
        app_identifier = entitlements.get("application-identifier", "")
        lines.append("profile_name=" + str(profile.get("Name", "")))
        lines.append("profile_uuid=" + str(profile.get("UUID", "")))
        lines.append("profile_app_id=" + str(app_identifier))
        expiry = profile.get("ExpirationDate")
        if expiry is not None:
            lines.append("profile_expiry=" + expiry.isoformat())
        else:
            lines.append("profile_expiry=")
        print("\n".join(lines))
        code = 0
    return code


if __name__ == "__main__":
    sys.exit(main())
