"""Exercise a binary archive and write the formatted bytes for comparison."""

import argparse
import codecs
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "tests" / "fixtures"
WINDOWS = os.name == "nt"


def run(command, cwd, status=0):
    result = subprocess.run(command, cwd=cwd, capture_output=True, timeout=20)
    if result.returncode != status:
        raise RuntimeError(f"{command}: expected {status}, got {result.returncode}\n"
                           f"{result.stdout!r}\n{result.stderr!r}")


def check(archive, output, work):
    shutil.unpack_archive(archive, work, **({} if WINDOWS else {"filter": "data"}))
    package, = work.iterdir()
    executable = package / ("pascal-format.exe" if WINDOWS else "pascal-format")
    config = package / "pascal-format.cfg"
    assert config.read_bytes() == (ROOT / "pascal-format.conservative.cfg").read_bytes()
    sources = work / "Revisão da aplicação ő"
    sources.mkdir()
    source = sources / "Minha unit edição.pas"
    preview = sources / "Minha unit edição.fmt.pas"

    tokyo = work / "tokyo.cfg"
    tree = ElementTree.parse(config)
    preprocessor = tree.find("PreProcessor")
    preprocessor.find("Enabled").text = "True"
    ElementTree.SubElement(preprocessor, "DefinedSymbols").text = "VER320,MSWINDOWS,WIN32"
    tree.write(tokyo, encoding="utf-8")

    def compare(name, initial, expected, profile=None):
        source.write_bytes(initial)
        options = [] if profile is None else [f"-config={profile}"]
        # The Tools command reads the saved input and writes a separate preview.
        run([executable, *options, "-clarify", "-out", "-f", "-y", source], sources)
        assert source.read_bytes() == initial, name
        actual = preview.read_bytes()
        assert actual == expected, name
        (output / f"{name}.pas").write_bytes(actual)

    for path in sorted(FIXTURES.glob("*.input.pas")):
        name = path.name.removesuffix(".input.pas")
        before = path.read_text(encoding="utf-8")
        after = (FIXTURES / f"{name}.expected.pas").read_text(encoding="utf-8")
        profile = tokyo if name in {"conditional_switches", "tokyo_ifopt_states"} else None
        for label, eol in (("lf", "\n"), ("crlf", "\r\n")):
            compare(f"{name}-utf8-{label}",
                    codecs.BOM_UTF8 + before.replace("\n", eol).encode(),
                    codecs.BOM_UTF8 + after.replace("\n", eol).encode(), profile)
        if name in {"encoding", "accented_identifiers", "escaped_identifiers"}:
            compare(f"{name}-cp1252-crlf", before.replace("\n", "\r\n").encode("cp1252"),
                    after.replace("\n", "\r\n").encode("cp1252"))

    for encoding, bom in (("cp1252", b""), ("utf-8", codecs.BOM_UTF8)):
        text = "program Demo;\r\n{Olá\r comment\n tail}\nbegin\r\n\r  Ação:='Preço';\rend."
        compare(f"mixed-{encoding}", bom + text.encode(encoding),
                bom + text.replace(":=", " := ").encode(encoding))

    clean = b"program Demo;\r\nbegin\r\n  A := 1;\r\nend.\r\n"
    drift = clean.replace(b"  A := 1;", b"A:=1;")
    invalid = b"program Demo;\r\nbegin\r\n  A := ;\r\nend.\r\n"
    for payload, status in ((clean, 0), (drift, 8), (invalid, 7)):
        source.write_bytes(payload)
        source.chmod(stat.S_IREAD)
        try:
            before = {path.name: (path.read_bytes(), path.stat().st_mtime_ns) for path in sources.iterdir()}
            run([executable, "-check", source], sources, status)
            assert {path.name: (path.read_bytes(), path.stat().st_mtime_ns)
                    for path in sources.iterdir()} == before
        finally:
            source.chmod(stat.S_IREAD | stat.S_IWRITE)

    if WINDOWS:
        cmd = Path(os.environ["SystemRoot"]) / "System32" / "cmd.exe"
        wrapper = package / "jformat.cmd"

        def invoke_wrapper(status):
            # /s removes the outer quotes around the command and its arguments.
            run(f'"{cmd}" /d /s /c ""{wrapper}" "{source}""', sources, status)

        original = b"program Demo;\r\nbegin\r\nA:=1;\r\nend.\r\n"
        expected = original.replace(b"A:=", b"  A := ")
        source.write_bytes(original)
        source.chmod(stat.S_IREAD)
        try:
            invoke_wrapper(7)
            run([executable, "-backup", "-y", source], sources, 7)
            assert not source.with_suffix(".bak.pas").exists()
            run([executable, "-clarify", "-out", "-f", "-y", source], sources)
            assert source.read_bytes() == original
            assert preview.read_bytes() == expected
            assert source.stat().st_file_attributes & stat.FILE_ATTRIBUTE_READONLY
        finally:
            source.chmod(stat.S_IWRITE)

        invoke_wrapper(0)
        assert source.read_bytes() == expected
        source.unlink()
        last_preview = preview.read_bytes()
        run([executable, "-clarify", "-out", "-f", "-y", source], sources, 7)
        assert not source.exists()  # A new, unsaved unit has no disk input.
        assert preview.read_bytes() == last_preview
        invoke_wrapper(7)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="Distribuição JCF ő ") as temporary:
        check(args.archive.resolve(), args.output.resolve(), Path(temporary))
    print(f"{len(list(args.output.glob('*.pas')))} byte comparisons validated")


if __name__ == "__main__":
    main()
