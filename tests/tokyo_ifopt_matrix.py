"""Compile and run the Tokyo IFOPT oracle, then verify formatter selection against it."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import string
import subprocess
from xml.etree import ElementTree as ET


LETTERS = string.ascii_uppercase
QUERIES = tuple(letter + sign for letter in LETTERS for sign in "+-")
DEFAULT_INPUTS = (
    "A8 B- C+ D+ E- F- G+ H+ I+ J- K- L+ M- N+ O+ P+ Q- R- "
    "S- T- U- V+ W- X+ YD Z1"
).split()
ALIASES = """
A ALIGN
B BOOLEVAL
C ASSERTIONS
D DEBUGINFO
G IMPORTEDDATA
H LONGSTRINGS
I IOCHECKS
L LOCALSYMBOLS
M TYPEINFO
O OPTIMIZATION
P OPENSTRINGS
Q OVERFLOWCHECKS
R RANGECHECKS
S STACKCHECKS
T TYPEDADDRESS
U SAFEDIVIDE
V VARSTRINGCHECKS
W STACKFRAMES
X EXTENDEDSYNTAX
Y REFERENCEINFO
Z MINENUMSIZE
Y DEFINITIONINFO
""".strip().splitlines()


def seeded(changes=()):
    settings = {setting[0]: setting for setting in DEFAULT_INPUTS}
    settings.update((setting[0], setting) for setting in changes)
    return list(settings.values())


def emit_query(query, marker):
    return [
        "{$IFOPT " + query + "}",
        f"  WriteLn( '{marker}_true' );",
        "{$ELSE}",
        f"  WriteLn( '{marker}_false' );",
        "{$ENDIF}",
    ]


def make_case(name, steps, queries=QUERIES, options=None, failure=None, compiler_reject=False):
    lines = ["program Probe;", "{$APPTYPE CONSOLE}", "begin"]
    for step, directive in enumerate(steps):
        if directive:
            lines.append("{$" + directive + "}")
        for index, query in enumerate(queries):
            lines.extend(emit_query(query, f"s{step:02}_q{index:02}"))
    lines.append("end.")
    return {
        "name": name,
        "source": "\r\n".join(lines) + "\r\n",
        "options": seeded() if options is None else options,
        "failure": failure,
        "compiler_reject": compiler_reject,
        "include": None,
    }


def generate_cases():
    yield make_case("compiler-defaults-unknown-to-formatter", [None], options=[], failure="exactly one")
    yield make_case("explicit-initial-context", [None])
    identity = make_case("compiler-target-symbols", [None], ())
    lines = ["program Probe;", "{$APPTYPE CONSOLE}", "begin"]
    for symbol in ("VER320", "MSWINDOWS", "WIN32", "WIN64", "FPC"):
        lines.extend([f"{{$IFDEF {symbol}}}", f"  WriteLn( '{symbol}_true' );",
                      "{$ELSE}", f"  WriteLn( '{symbol}_false' );", "{$ENDIF}"])
    identity["source"] = "\r\n".join([*lines, "end.", ""])
    yield identity
    for letter in LETTERS:
        yield make_case(f"flag-{letter}-plus", [None], options=seeded([letter + "+"]))
        yield make_case(f"flag-{letter}-minus", [None], options=seeded([letter + "-"]))
        yield make_case(f"standalone-{letter}", [letter + "+", letter + "- comment", letter + "+"],
                        options=seeded([letter + "-"]))
        yield make_case(f"combined-{letter}", [letter + "+,R-,Q+", "Q-,R+," + letter + "-"])
    for line in ALIASES:
        letter, alias = line.split()
        if letter == "Z":
            continue
        yield make_case(f"long-{alias}", [alias + " ON", alias + " OFF", alias + " ON"],
                        options=seeded([letter + "-"]))
    yield make_case("numeric-alignment", ["A1", "A2", "A4", "A8", "A16", "ALIGN 1", "ALIGN 2",
                                           "ALIGN 4", "ALIGN 8", "ALIGN 16"])
    yield make_case("numeric-enum-size", ["Z1", "Z2", "Z4", "MINENUMSIZE 1",
                                          "MINENUMSIZE 2", "MINENUMSIZE 4"])
    for option in ("A1", "A2", "A4", "A8", "A16", "Z1", "Z2", "Z4", "YD"):
        yield make_case("initial-" + option, [None], options=seeded([option]))
    for debug in ("D+", "D-"):
        for local in ("L+", "L-"):
            for references in ("Y+", "Y-", "YD"):
                other_debug = "D-" if debug == "D+" else "D+"
                other_local = "L-" if local == "L+" else "L+"
                yield make_case(
                    "interaction-" + debug + local + references,
                    [None, other_debug, other_local, "REFERENCEINFO ON", "DEFINITIONINFO OFF",
                     "DEFINITIONINFO ON", "REFERENCEINFO OFF", "YD", debug, local],
                    ("D+", "D-", "L+", "L-", "Y+", "Y-"),
                    options=seeded((debug, local, references)),
                )
    yield make_case("combined-special", ["A1,Z2,R+", "A16,Z4,R-", "Yd,Q+,R+,Z1",
                                         "R+,Yd,Q+,Z1", "Y+,Q+,Z1", "Y-,A1,Z4"])
    for setting in ("A1", "A2", "A4", "A8", "A16", "A+", "A-", "Z1", "Z2", "Z4",
                    "Z+", "Z-", "YD", "Y+", "Y-"):
        yield make_case("numeric-list-" + setting, [setting + ",Z2,R-"],
                        ("A+", "A-", "R+", "R-", "Z+", "Z-", "Y+", "Y-"), options=seeded(["R+"]))
    yield make_case("spacing-comments", ["R+ ,Q+", "R- annotation", "ALIGN 1,R+", "MINENUMSIZE 2,R+"],
                    ("R+", "R-", "Q+", "Q-", "A+", "A-", "Z+", "Z-", "R+ annotation"))
    yield make_case("malformed-switch-list", ["R-, Q+"], ("R+",),
                    failure="Unsupported compiler switch list", compiler_reject=True)
    yield make_case("unsupported-long-query", [None], ("RANGECHECKS OFF",),
                    failure="unsupported IFOPT", compiler_reject=True)
    yield make_case("unsupported-numeric-query", ["Z1"], ("Z1",),
                    failure="unsupported IFOPT", compiler_reject=True)
    yield make_case("unsupported-reference-query", ["YD"], ("YD",),
                    failure="unsupported IFOPT", compiler_reject=True)
    yield make_case("invalid-enum-size", ["MINENUMSIZE ON"], ("Z+",),
                    failure="Unsupported compiler switch", compiler_reject=True)
    yield make_case("unknown-initial-Y", [None], ("Y+",), options=["D-", "L+"], failure="exactly one")
    yield make_case("unknown-initial-Z", [None], ("Z-",), options=["D-", "L+"], failure="exactly one")
    yield make_case("known-after-switch", ["Z1,D-,Y+", "DEFINITIONINFO ON"], ("Y+", "Y-", "Z+", "D-"),
                    options=[])
    include_case = make_case("active-include", ["I State.inc"], ("R+", "Y+"), failure="active include")
    include_case["include"] = "{$R+}{$YD}\r\n"
    yield include_case
    nested = make_case("nested-inactive-switches", [], options=seeded(["R-", "YD"]))
    nested["source"] = "\r\n".join(
        ["program Probe;", "{$APPTYPE CONSOLE}", "begin", "{$IFOPT R+}", "{$I Missing.inc}", "{$Y-}",
         *emit_query("R+", "inactive_nested"), "{$ELSE}", "{$IFDEF NEVER}", "{$Z4}", "{$Y+}",
         "{$ENDIF}", *emit_query("Y+", "active_nested"), "{$ENDIF}",
         *emit_query("Z+", "after_nested"), "end.", ""]
    )
    yield nested

    yield from syntax_cases()


def syntax_cases():
    options = seeded(["A1", "Q+", "R-", "Y-", "Z1"])
    accepted_settings = (
        ("short-trailing-space", "Z1 "),
        ("short-trailing-tab", "YD\t"),
        ("short-trailing-newline", "A16\r\n"),
        ("signed-attached-annotation", "R+Q-"),
        ("numeric-attached-annotation", "Z4annotation"),
        ("alignment-attached-annotation", "A16annotation"),
        ("yd-separated-annotation", "YD annotation"),
        ("yd-punctuation-annotation", "YD+"),
        ("list-space-before-comma", "R+ ,Q-"),
        ("list-tab-before-comma", "R+\t,Q-"),
        ("list-newline-before-comma", "R+\r\n,Q-"),
        ("yd-list-termination", "R+,YD, ????"),
        ("a16-list-termination", "R+,A16,,Q-"),
        ("long-form-tab", "RANGECHECKS\tON"),
        ("long-form-spaces", "RANGECHECKS  ON"),
        ("long-form-mixed-case", "rangeChecks oN"),
        ("long-form-annotation", "RANGECHECKS ON OFF"),
        ("long-form-comma", "ALIGN 16,Q-"),
    )
    for name, directive in accepted_settings:
        yield make_case("syntax-" + name, [directive], options=options)

    malformed_settings = (
        ("space-after-dollar-z", " Z1"),
        ("space-after-dollar-y", " YD"),
        ("space-after-dollar-a", " A16"),
        ("tab-after-dollar", "\tYD"),
        ("newline-after-dollar", "\r\nA16"),
        ("long-form-space-after-dollar", " RANGECHECKS ON"),
        ("empty", ""),
        ("whitespace-only", " "),
        ("space-inside-enum", "Z 1"),
        ("tab-inside-reference", "Y\tD"),
        ("space-before-resource-sign", "R +"),
        ("unsigned-switch", "Q"),
        ("numeric-ordinary-switch", "Q1"),
        ("reference-attached-identifier", "YDannotation"),
        ("reference-attached-digit", "YD1"),
        ("enum-invalid-size", "Z3"),
        ("enum-multidigit", "Z10"),
        ("alignment-invalid-size", "A3"),
        ("alignment-leading-zero", "A01"),
        ("alignment-invalid-suffix", "A160"),
        ("list-space-after-comma", "R+, Q-"),
        ("list-tab-after-comma", "R+,\tQ-"),
        ("list-newline-after-comma", "R+,\r\nQ-"),
        ("list-empty-item", "R+,,Q-"),
        ("list-trailing-comma", "R+,"),
        ("list-trailing-comma-space", "R+, "),
        ("list-unsupported-item", "R+,Q1"),
        ("list-invalid-enum-size", "R+,Z3,Q-"),
        ("long-form-newline", "RANGECHECKS\r\nON"),
        ("long-form-no-argument", "RANGECHECKS"),
        ("long-form-equals", "RANGECHECKS=ON"),
        ("long-form-comma-before-argument", "RANGECHECKS,ON"),
        ("long-form-sign", "RANGECHECKS +"),
        ("long-form-identifier-suffix", "RANGECHECKS ONsuffix"),
        ("long-form-digit-suffix", "RANGECHECKS ON1"),
        ("long-form-invalid-enum", "MINENUMSIZE 8"),
        ("long-form-invalid-alignment", "ALIGN 32"),
        ("unknown-switch-name", "MYSTERYSWITCH 3"),
    )
    for name, directive in malformed_settings:
        case = make_case("syntax-" + name, [directive or " "], options=options,
                         failure="", compiler_reject=True)
        if not directive:
            case["source"] = case["source"].replace("{$ }", "{$}", 1)
        yield case
    alternate = make_case("syntax-paren-space-after-dollar", [" Z1"], options=options,
                          failure="Invalid compiler directive spelling", compiler_reject=True)
    alternate["source"] = alternate["source"].replace("{$ Z1}", "(*$ Z1*)", 1)
    yield alternate

    for name, directive in (
        ("tab-before-sign", "Q\t-"),
        ("long-form-sign-suffix", "RANGECHECKS ON+"),
        ("long-form-leading-zero", "ALIGN 016"),
        ("long-form-numeric-suffix", "MINENUMSIZE 1suffix"),
        ("unknown-option-punctuation", "WRITEABLECONST ON+"),
    ):
        yield make_case("syntax-unmodeled-" + name, [directive], options=options, failure="")

    for name, directive, compiler_reject, failure in (
        ("query-tab", "IFOPT\tR+", False, None),
        ("query-spaces", "IFOPT  R+", False, None),
        ("query-trailing-newline", "IFOPT R+\r\n", False, None),
        ("query-space-after-dollar", " IFOPT R+", True, ""),
        ("query-tab-after-dollar", "\tIFOPT R+", True, ""),
        ("query-newline-before-option", "IFOPT\r\nR+", True, ""),
        ("query-no-separation", "IFOPTR+", True, ""),
        ("query-parenthesized", "IFOPT(R+)", True, ""),
        ("query-space-before-sign", "IFOPT R +", True, ""),
        ("query-empty", "IFOPT", True, ""),
        ("query-attached-identifier", "IFOPT R+suffix", False, ""),
        ("query-attached-list", "IFOPT R+,Q-", False, ""),
    ):
        case = make_case("syntax-" + name, [None], ("R+",), options=options,
                         failure=failure, compiler_reject=compiler_reject)
        case["source"] = case["source"].replace("{$IFOPT R+}", "{$" + directive + "}", 1)
        yield case


    for name, directive, compiler_reject in (
        ("inactive-switch-arguments", "{$R+, Q-}{$YDannotation}{$RANGECHECKS OFFsuffix}", False),
        ("inactive-bad-header", "{$ Z1}", True),
        ("inactive-bad-query", "{$IFOPT R +}{$ENDIF}", True),
        ("inactive-ordinary-comments", "{ $ Z1}(* $ YD*)", False),
    ):
        case = make_case("syntax-" + name, [None], ("R+", "Q+"), options=options,
                         failure="" if compiler_reject else None, compiler_reject=compiler_reject)
        case["source"] = case["source"].replace("begin\r\n", "begin\r\n{$IFDEF NEVER}\r\n" +
                                               directive + "\r\n{$ENDIF}\r\n", 1)
        yield case

    for word in ("ELSE", "ENDIF"):
        case = make_case("syntax-leading-space-" + word.lower(), [None], ("R+",), options=options,
                         failure="Invalid compiler directive spelling", compiler_reject=True)
        case["source"] = case["source"].replace("{$" + word + "}", "{$ " + word + "}", 1)
        yield case


def compile_matrix(compiler, root, workers):
    root.mkdir()
    temp = root / "temp"
    temp.mkdir()
    env = dict(os.environ, TEMP=str(temp), TMP=str(temp))

    def compile_case(case):
        folder = (root / case["name"]).resolve()
        folder.mkdir()
        source = folder / "Probe.dpr"
        source.write_bytes(case["source"].encode("ascii"))
        if case["include"] is not None:
            (folder / "State.inc").write_bytes(case["include"].encode("ascii"))
        flags = ["-$" + setting for setting in case["options"]]
        compiled = subprocess.run(
            [compiler, "-Q", "-B", *flags, source.name], cwd=folder, env=env, capture_output=True, timeout=60
        )
        case["compiler_exit"] = compiled.returncode
        case["diagnostics"] = (compiled.stdout + compiled.stderr).decode("cp1252", errors="replace")
        assert (compiled.returncode != 0) == case["compiler_reject"], (case["name"], case["diagnostics"])
        case["markers"] = []
        if not compiled.returncode:
            runtime = subprocess.run([folder / "Probe.exe"], cwd=folder, env=env,
                                     capture_output=True, check=True, timeout=30)
            case["markers"] = runtime.stdout.decode("ascii").splitlines()
            assert case["markers"], case["name"]
        return case

    with ThreadPoolExecutor(max_workers=workers) as pool:
        cases = list(pool.map(compile_case, generate_cases()))
    return {"compiler": str(compiler), "cases": cases}


def verify_matrix(matrix, formatter, config, target, root, workers):
    root.mkdir()

    def verify_case(case):
        folder = root / case["name"]
        folder.mkdir()
        source = folder / "Probe.dpr"
        before = case["source"].encode("ascii")
        source.write_bytes(before)
        if case["include"] is not None:
            (folder / "State.inc").write_bytes(case["include"].encode("ascii"))
        configured = folder / "selected.cfg"
        tree = ET.parse(config)
        section = tree.find("PreProcessor")
        section.find("Enabled").text = "True"
        ET.SubElement(section, "DefinedSymbols").text = f"VER320,MSWINDOWS,{target}"
        ET.SubElement(section, "DefinedOptions").text = ",".join(case["options"])
        tree.write(configured, encoding="utf-8")
        backup = folder / "Probe.bak.dpr"
        backup.write_bytes(b"existing backup")
        output = folder / "output.dpr"
        args = [formatter, f"-config={configured}"]
        if case["failure"] is not None:
            output.write_bytes(b"existing output")
            snapshot = {path.name: path.read_bytes() for path in folder.iterdir()}
            for mode in (["-check"], ["-inplace"], ["-backup"], ["-out", str(output)]):
                process = subprocess.run([*args, *mode, source], cwd=folder, capture_output=True, timeout=60)
                log = process.stdout + process.stderr
                assert process.returncode == 7 and case["failure"].encode() in log, (case["name"], mode, log)
                assert {path.name: path.read_bytes() for path in folder.iterdir()} == snapshot, (
                    case["name"], mode, "source, backup, output or directory contents changed")
        else:
            process = subprocess.run([*args, "-out", output, source], cwd=folder, capture_output=True, timeout=60)
            log = process.stdout + process.stderr
            assert source.read_bytes() == before, (case["name"], "source changed", log)
            assert backup.read_bytes() == b"existing backup", (case["name"], "backup changed", log)
            assert not list(folder.glob(".jcf-*.tmp")), (case["name"], "left staging file")
            assert process.returncode == 0, (case["name"], log)
            expected = before
            for marker in case["markers"]:
                old = f"WriteLn( '{marker}' );".encode("ascii")
                new = f"WriteLn('{marker}');".encode("ascii")
                assert old in expected, (case["name"], marker)
                expected = expected.replace(old, new, 1)
            actual = output.read_bytes()
            if actual != expected:
                import re
                expected_markers = set(case["markers"])
                actual_markers = {
                    marker.decode("ascii") for marker in re.findall(rb"WriteLn\('([a-zA-Z_0-9]+)'\);", actual)
                }
                raise AssertionError((case["name"], "compiler and formatter selected different spans",
                                      sorted(expected_markers - actual_markers)[:20],
                                      sorted(actual_markers - expected_markers)[:20]))
            check = subprocess.run([formatter, f"-config={configured}", "-check", output], cwd=folder,
                                   capture_output=True, timeout=60)
            assert check.returncode == 0 and output.read_bytes() == expected, (case["name"], check.stdout)
        return {"case": case["name"], "exit": process.returncode, "active_markers": len(case["markers"])}

    def record(case):
        try:
            return verify_case(case)
        except (AssertionError, OSError, subprocess.SubprocessError) as error:
            return {"case": case["name"], "error": str(error)}

    with ThreadPoolExecutor(max_workers=workers) as pool:
        return list(pool.map(record, matrix["cases"]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    compile_parser = commands.add_parser("compile")
    compile_parser.add_argument("compiler", type=Path)
    compile_parser.add_argument("work", type=Path)
    verify_parser = commands.add_parser("verify")
    for name in ("matrix", "formatter", "config", "work"):
        verify_parser.add_argument(name, type=Path)
    verify_parser.add_argument("--target", choices=("WIN32", "WIN64"), required=True)
    for command in (compile_parser, verify_parser):
        command.add_argument("--workers", type=int, default=8)
    args = parser.parse_args()
    if args.command == "compile":
        result = compile_matrix(args.compiler.resolve(), args.work.resolve(), args.workers)
    else:
        matrix = json.loads(args.matrix.read_text(encoding="utf-8-sig"))
        result = verify_matrix(matrix, args.formatter.resolve(), args.config.resolve(),
                               args.target, args.work.resolve(), args.workers)
    print(json.dumps(result, indent=2))
    if args.command == "verify" and any("error" in row for row in result):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
