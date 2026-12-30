from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile


def package_sources():
    root = Path(__file__).resolve().parents[1]
    output = root / "output"
    output.mkdir(exist_ok=True)
    entries = {
        ".gitignore", "README.md", "LICENSE", "Cargo.toml", "Cargo.lock", "Makefile",
        "app/pubspec.yaml", "app/pubspec.lock", "scripts/source_archive.py",
    }
    directories = {
        "crates": {".toml", ".rs", ".h", ".json"},
        "db": {".sql"},
        "docs": {".md", ".png", ".json", ".jsonl"},
        "app/lib": {".dart"},
        "app/runner": {".swift", ".xcconfig", ".entitlements"},
    }
    for directory, suffixes in directories.items():
        for path in (root / directory).rglob("*"):
            if path.is_file() and not path.is_symlink() and path.suffix in suffixes:
                entries.add(path.relative_to(root).as_posix())

    with TemporaryDirectory(dir=output) as staging:
        archive = Path(staging) / "MeterLab-source.zip"
        with ZipFile(archive, "w", compression=ZIP_DEFLATED) as bundle:
            for name in sorted(entries):
                bundle.write(root / name, "MeterLab/" + name)
        with ZipFile(archive) as bundle:
            if bundle.testzip() is not None or "MeterLab/docs/详细设计.md" not in bundle.namelist():
                raise ValueError("源码包校验失败")
        archive.replace(output / archive.name)


if __name__ == "__main__":
    package_sources()
