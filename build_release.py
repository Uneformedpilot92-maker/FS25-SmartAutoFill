"""Crea gli ZIP della mod e dei sorgenti, senza modificare l'installazione FS25."""
from __future__ import annotations

import argparse
from hashlib import sha256
from pathlib import Path
import zipfile

from validate_package import validate

VERSION = "0.7.1.0"


def write_zip(target: Path, files: list[tuple[Path, str]]) -> None:
    # Data e ordine fissi rendono riproducibili gli archivi a parita' di sorgenti.
    with zipfile.ZipFile(target, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path, name in sorted(files, key=lambda item: item[1]):
            info = zipfile.ZipInfo(name, date_time=(2026, 10, 25, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            archive.writestr(info, path.read_bytes(), compresslevel=9)


def main() -> None:
    root = Path(__file__).resolve().parent
    validate(root)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=root / "dist")
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    mod = root / "FS25_SmartAutoFill"
    mod_files = [(path, path.relative_to(mod).as_posix()) for path in mod.rglob("*") if path.is_file()]
    install = output / "FS25_SmartAutoFill.zip"
    source = output / f"FS25_SmartAutoFill_{VERSION}_sorgenti_e_test.zip"
    write_zip(install, mod_files)
    files = []
    for path in root.rglob("*"):
        if not path.is_file() or path.is_relative_to(output):
            continue
        relative = path.relative_to(root)
        if any(part in {"__pycache__", ".git", "dist"} for part in relative.parts):
            continue
        if path.suffix in {".pyc", ".pyo"}:
            continue
        files.append((path, relative.as_posix()))
    write_zip(source, files)
    manifest = output / f"SHA256_SmartAutoFill_{VERSION}.txt"
    manifest.write_text("".join(f"{sha256(path.read_bytes()).hexdigest()}  {path.name}\n" for path in (install, source)), encoding="utf-8")
    print(f"Creato: {install}\nCreato: {source}\nCreato: {manifest}")


if __name__ == "__main__":
    main()
