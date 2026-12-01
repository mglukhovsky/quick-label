#!/usr/bin/env python3
"""Rebuild bundled symbol fonts/catalog; requires fonttools[woff]."""
import base64
import hashlib
import io
import json
from pathlib import Path
import re
import tarfile
import urllib.request

from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / ".build/symbol-sources"
OUTPUT = ROOT / "Sources/QuickLabelCore/Resources/Symbols"
PACKAGES = {
    "fa": ("@fortawesome/fontawesome-free", "6.7.2", "fontawesome-free",
           "JUOtgFW6k9u4Y+xeIaEiLr3+cjoUPiAuLXoyKOJSia6Duzb7pq+A76P9ZdPDoAoxHdHzq6gE9/jKBGXlZT8FbA==",
           "package/webfonts/fa-solid-900.ttf", "package/LICENSE.txt"),
    "material": ("material-symbols", "0.49.0", "material-symbols",
                 "3yFCfEA1+gZPsTJYXWbEmNgxvm0pFpXuVIyUMJzjajMGpZ5vOTPan4p8VO1x0pIAE2fPmf/N9ZZuGiFfTyLF3Q==",
                 "package/material-symbols-rounded.woff2", "package/LICENSE"),
    "bootstrap": ("bootstrap-icons", "1.13.2", "bootstrap-icons",
                  "fAU1Ly3dH7hwRg+CB8EZ0Vl0fF80zgXHeUVJyfUOKzoURr+TbwISbCW5tKUoQLERaWYG2emTCybcPbD96hdD1A==",
                  "package/font/fonts/bootstrap-icons.woff", "package/LICENSE"),
    "tabler": ("@tabler/icons-webfont", "3.54.0", "icons-webfont",
               "VBHJUf5l0RW+jazg112iD26FEFymcA2g+NYG/4CB2hH1K+PtNm0Ms7o0Mv3NbpoVeNW94XaJhriqBfcZCMcEOw==",
               "package/dist/fonts/tabler-icons.ttf", "package/LICENSE"),
    "phosphor": ("@phosphor-icons/web", "2.1.2", "web",
                 "rPAR9o/bEcp4Cw4DEeZHXf+nlGCMNGkNDRizYHM47NLxz9vvEHp/Tt6FMK1NcWadzw/pFDPnRBGi/ofRya958A==",
                 "package/src/regular/Phosphor.ttf", "package/LICENSE"),
}


def fetch(url, path):
    if not path.exists():
        with urllib.request.urlopen(url, timeout=90) as response:
            path.write_bytes(response.read())
    return path.read_bytes()


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    catalog = []
    provenance = []
    for prefix, (package, version, basename, integrity, font_path, license_path) in PACKAGES.items():
        url = f"https://registry.npmjs.org/{package}/-/{basename}-{version}.tgz"
        data = fetch(url, CACHE / f"{prefix}.tgz")
        if base64.b64encode(hashlib.sha512(data).digest()).decode() != integrity:
            raise ValueError(f"Integrity check failed: {package}")
        with tarfile.open(fileobj=io.BytesIO(data)) as archive:
            def read(path):
                return archive.extractfile(path).read()
            font_bytes = read(font_path)
            font = TTFont(io.BytesIO(font_bytes))
            cmap = font.getBestCmap()
            font_name = font["name"].getDebugName(6)
            if font_path.endswith(".ttf"):
                (OUTPUT / f"{prefix}.ttf").write_bytes(font_bytes)
            else:
                font.flavor = None
                font.save(OUTPUT / f"{prefix}.ttf")
            (OUTPUT / f"{prefix}-LICENSE.txt").write_bytes(read(license_path))
            entries = []
            if prefix == "fa":
                metadata = json.loads(read("package/metadata/icon-families.json"))
                for name, item in metadata.items():
                    if {"family": "classic", "style": "solid"} in item["familyStylesByLicense"]["free"]:
                        entries.append((name, int(item["unicode"], 16), item["label"],
                                        " ".join(item.get("search", {}).get("terms", []))))
            elif prefix == "material":
                codepoints_url = ("https://raw.githubusercontent.com/google/material-design-icons/master/"
                                  "variablefont/MaterialSymbolsRounded%5BFILL,GRAD,opsz,wght%5D.codepoints")
                codepoints = fetch(codepoints_url, CACHE / "material.codepoints")
                if hashlib.sha256(codepoints).hexdigest() != "a7404d9e5a1b63f496cf05ace45d386075886b5a7f123fba9f29527cb6006fde":
                    raise ValueError("Material codepoint source changed; review and update its checksum.")
                for line in codepoints.decode().splitlines():
                    name, code = line.split()
                    if int(code, 16) in cmap:
                        entries.append((name.replace("_", "-"), int(code, 16), name.replace("_", " "), ""))
            elif prefix == "bootstrap":
                entries = [(name, code, name.replace("-", " "), "")
                           for name, code in json.loads(read("package/font/bootstrap-icons.json")).items()]
            elif prefix == "tabler":
                css = read("package/dist/tabler-icons.css").decode()
                entries = [(name, int(code, 16), name.replace("-", " "), "")
                           for name, code in re.findall(r'\.ti-([\w-]+):before\s*\{\s*content:\s*"\\([0-9a-f]+)"', css)]
            else:
                metadata = json.loads(read("package/src/regular/selection.json"))
                entries = [(item["properties"]["name"], item["properties"]["code"],
                            item["properties"]["name"].replace("-", " "), "")
                           for item in metadata["icons"]]
            if not entries:
                raise ValueError(f"Empty symbol catalog: {prefix}")
            for name, code, title, description in entries:
                if code not in cmap:
                    raise ValueError(f"Missing glyph for {prefix}-{name}")
                catalog.append(dict(code=f"{prefix}-{name}", setID=prefix, name=title.title(),
                                    description=description or title, glyph=chr(code), fontName=font_name))
            provenance.append(dict(package=package, version=version, url=url, sha512=integrity,
                                   font=font_path, fontName=font_name, count=len(entries)))
            print(f"{prefix}: {len(entries)} symbols; font {font_name}")
    if len({item["code"] for item in catalog}) != len(catalog):
        raise ValueError("Duplicate symbol codes")
    (OUTPUT / "catalog.json").write_text(json.dumps(catalog, ensure_ascii=True, separators=(",", ":")) + "\n")
    (OUTPUT / "sources.json").write_text(json.dumps(provenance, indent=2) + "\n")


if __name__ == "__main__":
    main()
