"""Create a binary archive with the canonical profile and license notices."""

import argparse
import os
from pathlib import Path
import re
import shutil
import tempfile

DIST = Path(__file__).resolve().parent
ROOT = DIST.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", help="Version without the tag prefix, e.g. 1.0.0")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version):
        parser.error("Expected a version in MAJOR.MINOR.PATCH form")

    windows = os.name == "nt"
    platform = "windows" if windows else "linux"
    executable = "pascal-format.exe" if windows else "pascal-format"
    name = f"jcf-{args.version}-{platform}-x64"

    with tempfile.TemporaryDirectory() as temporary:
        package = Path(temporary) / name
        package.mkdir()
        shutil.copy2(ROOT / executable, package)
        shutil.copyfile(ROOT / "pascal-format.conservative.cfg", package / "pascal-format.cfg")
        shutil.copyfile(ROOT / "LICENSE.md", package / "LICENSE.md")
        shutil.copyfile(ROOT / "docs" / "distribuicao.md", package / "LEIA-ME.md")
        shutil.copyfile(DIST / "NOTICE.md", package / "NOTICE.md")
        for licenses in ("licenses-fpc", "licenses-lazutils"):
            shutil.copytree(DIST / licenses, package / licenses)
        if windows:
            for file in ("jformat.cmd", "install.ps1"):
                shutil.copyfile(DIST / file, package / file)

        archive = shutil.make_archive(
            str(args.output.resolve() / name), "zip" if windows else "gztar",
            root_dir=temporary, base_dir=name,
        )
        print(archive)


if __name__ == "__main__":
    main()
