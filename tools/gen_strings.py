#!/usr/bin/env python3
"""Genera Resources/{es,en}.lproj/Localizable.strings desde strings_data.py
y comprueba que todas las claves usadas en el código tienen traducción.

Uso: python3 tools/gen_strings.py [--check]
  --check  solo comprueba (para la integración continua); no escribe.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from strings_data import S  # noqa: E402

DYNAMIC = [
    "display.umbralConsole", "display.qemuWindow", "edition.pro", "edition.home",
    "language.es-ES", "language.es-MX", "language.en-US", "language.en-GB",
    "screenReader.narrator", "screenReader.nvda", "usbPolicy.keepOnMac", "usbPolicy.askEachTime",
] + ["guest." + g for g in [
    "drivers-installed", "nvda-downloading", "nvda-installing", "nvda-ready", "nvda-failed",
    "nvda-bad-signature", "ready", "agent-started", "partition-extended", "partition-nochange",
    "partition-failed"]]


def used_keys():
    keys = set()
    pattern = re.compile(r'L10n\.tr\("([^"]+)"')
    for base, _, files in os.walk(os.path.join(ROOT, "Sources")):
        for name in files:
            if name.endswith(".swift"):
                with open(os.path.join(base, name), encoding="utf-8") as f:
                    for key in pattern.findall(f.read()):
                        if "\\(" not in key:
                            keys.add(key)
    return keys | set(DYNAMIC)


def esc(text):
    return text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def main():
    check_only = "--check" in sys.argv
    need = used_keys()
    missing = sorted(need - set(S))
    unused = sorted(set(S) - need)
    ok = True
    if missing:
        print("Claves sin traducir:", ", ".join(missing))
        ok = False
    if unused:
        print("Aviso, claves sin usar:", ", ".join(unused))
    spec = re.compile(r"%(?:ld|@|d)")
    for key, (es, en) in S.items():
        if spec.findall(key) != spec.findall(es) or spec.findall(key) != spec.findall(en):
            print("Formato distinto en", key)
            ok = False
    if not ok:
        sys.exit(1)
    if check_only:
        print("Cadenas correctas:", len(S))
        return
    for lang, idx in (("es", 0), ("en", 1)):
        folder = os.path.join(ROOT, "Resources", f"{lang}.lproj")
        os.makedirs(folder, exist_ok=True)
        with open(os.path.join(folder, "Localizable.strings"), "w", encoding="utf-8") as f:
            f.write(f"/* Umbral ({lang}). Generado por tools/gen_strings.py; no editar a mano. */\n\n")
            for key in sorted(S):
                f.write(f'"{esc(key)}" = "{esc(S[key][idx])}";\n')
    print("Escritas", len(S), "cadenas")


if __name__ == "__main__":
    main()
