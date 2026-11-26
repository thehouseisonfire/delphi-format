"""Run the CLI regression suite with python3 -m unittest discover -s tests."""

import codecs
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from xml.etree import ElementTree

HERE = Path(__file__).resolve().parent
EXECUTABLE = Path(os.environ.get("JCF_EXECUTABLE", HERE.parent / "pascal-format")).resolve()
CONFIG = HERE.parent / "pascal-format.conservative.cfg"


def fixture(name, kind):
    return (HERE / "fixtures" / f"{name}.{kind}.pas").read_text(encoding="utf-8")


class ConservativeFormattingTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.work = Path(directory.name)
        self.source = self.work / "source.pas"
        self.output = self.work / "output.pas"
        self.backup = self.work / "source.bak.pas"

    def run_formatter(self, *options, config=CONFIG, success=True):
        result = subprocess.run(
            [str(EXECUTABLE), f"-config={config}", *map(str, options), str(self.source)],
            cwd=self.work,
            capture_output=True,
            check=False,
        )
        if success:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0)
        return result

    def check_fixture(self, name, encoding="utf-8", newline="\n", bom=b"", *, config=CONFIG):
        source, expected = (
            bom + fixture(name, kind).replace("\n", newline).encode(encoding)
            for kind in ("input", "expected")
        )
        self.source.write_bytes(source)
        self.run_formatter("-out", self.output, config=config)
        self.assertEqual(self.source.read_bytes(), source)
        self.assertEqual(self.output.read_bytes(), expected)

        self.run_formatter("-inplace", config=config)
        self.assertEqual(self.source.read_bytes(), expected)
        formatted_stat = self.source.stat()
        self.run_formatter("-inplace", config=config)
        self.assertEqual(self.source.read_bytes(), expected)
        self.assertEqual(self.source.stat().st_mtime_ns, formatted_stat.st_mtime_ns)

    def test_continuations(self):
        self.check_fixture("continuations")

    def test_assignment_alignment_and_if_else_chain(self):
        self.check_fixture("layout")

    def test_existing_declaration_alignment(self):
        self.check_fixture("declarations")

    def test_nested_typed_constant_initializer_alignment(self):
        self.check_fixture("constant_initializers")

    def test_double_slash_comment_spacing(self):
        self.check_fixture("double_slash")

    def test_double_slash_comment_spacing_in_windows_1252(self):
        self.check_fixture("double_slash", encoding="cp1252", newline="\r\n")

    def test_comment_spacing_options_are_independent_and_opt_in(self):
        for after, before, expected_line in (
            (True, False, b"  Total := 1;// Comment"),
            (False, True, b"  Total := 1; //Comment"),
            (False, False, b"  Total := 1;//Comment"),
        ):
            with self.subTest(after=after, before=before):
                config = ElementTree.parse(CONFIG)
                comments = config.getroot().find("Comments")
                if not after:
                    comments.remove(comments.find("SpaceAfterDoubleSlash"))
                if not before:
                    comments.remove(comments.find("SpaceBeforeInlineComment"))
                config_path = self.work / "format.cfg"
                config.write(config_path)

                prefix = b"program CommentSpacing;\nbegin\n"
                suffix = b"\nend.\n"
                self.source.write_bytes(prefix + b"  Total := 1;//Comment" + suffix)
                self.run_formatter("-inplace", config=config_path)
                self.assertEqual(self.source.read_bytes(), prefix + expected_line + suffix)

    def test_whitespace_only_double_slash_comment_is_preserved(self):
        source = b"program EmptyComment;\nbegin\n  //\t\nend.\n"
        self.source.write_bytes(source)
        self.run_formatter("-inplace")
        self.assertEqual(self.source.read_bytes(), source)

    def test_inline_chained_conditionals_keep_their_lines_and_case(self):
        self.check_fixture("chained_conditionals")

    def test_line_layout_of_conditionals_loops_and_handlers(self):
        self.check_fixture("control_flow")

    def test_line_preservation_overrides_source_transformations(self):
        config = ElementTree.parse(CONFIG)
        root = config.getroot()
        transforms = root.find("Transform")
        ElementTree.SubElement(transforms, "BeginEndStyle").text = "2"
        ElementTree.SubElement(transforms, "SortUsesProgram").text = "True"
        ElementTree.SubElement(transforms, "SortUsesBreakOnReturn").text = "False"
        root.find("Comments/PreserveCommentText").text = "False"
        config_path = self.work / "format.cfg"
        config.write(config_path)

        self.check_fixture("control_flow", newline="\r\n", config=config_path)

    def test_built_in_type_casing_can_be_enabled_explicitly(self):
        config = ElementTree.parse(CONFIG)
        caps = config.getroot().find("Capitalisation")
        caps.find("Enabled").text = "True"
        ElementTree.SubElement(caps, "Types").text = "1"
        config_path = self.work / "format.cfg"
        config.write(config_path)

        self.source.write_bytes(b"program Caps;\nvar Text: String;\nbegin\nend.\n")
        self.run_formatter("-inplace", config=config_path)
        self.assertEqual(self.source.read_bytes(), b"program Caps;\nvar Text: string;\nbegin\nend.\n")

    def test_encoding_bom_and_newlines(self):
        for encoding, bom in (
            ("cp1252", b""),
            ("utf-8", b""),
            ("utf-8", codecs.BOM_UTF8),
        ):
            for newline in ("\n", "\r\n"):
                with self.subTest(encoding=encoding, bom=bom, newline=newline):
                    self.check_fixture("encoding", encoding, newline, bom)

    def test_preservation_overrides_legacy_wrapping_and_alignment(self):
        config = ElementTree.parse(CONFIG)
        for section, options in {
            "Returns": {
                "WhenRebreakLines": "2",
                "MaxLineLength": "40",
                "RemoveExpressionReturns": "True",
                "RemoveProcedureDefReturns": "True",
                "ReturnChars": "1",
            },
            "Align": {"AlignAssign": "True"},
        }.items():
            for name, value in options.items():
                ElementTree.SubElement(config.getroot().find(section), name).text = value
        config_path = self.work / "format.cfg"
        config.write(config_path)

        for name in ("continuations", "layout"):
            with self.subTest(fixture=name):
                self.source.write_bytes(fixture(name, "input").replace("\n", "\r\n").encode("utf-8"))
                self.run_formatter("-inplace", config=config_path)
                self.assertEqual(
                    self.source.read_bytes(),
                    fixture(name, "expected").replace("\n", "\r\n").encode("utf-8"),
                )

    def test_preserves_missing_final_newline(self):
        self.source.write_bytes(b"program Endings;\r\nbegin\r\nA:=1;\r\nend.")
        self.run_formatter("-inplace")
        self.assertEqual(self.source.read_bytes(), b"program Endings;\r\nbegin\r\n  A := 1;\r\nend.")

    def test_backup_contains_original_bytes(self):
        source, expected = (
            fixture("encoding", kind).replace("\n", "\r\n").encode("cp1252")
            for kind in ("input", "expected")
        )
        self.source.write_bytes(source)
        self.backup.write_bytes(b"previous backup")
        self.run_formatter("-backup")
        self.assertEqual(self.source.read_bytes(), expected)
        self.assertEqual(self.backup.read_bytes(), source)

    def test_bad_input_does_not_replace_source_or_backup(self):
        invalid = {
            "UTF-16": codecs.BOM_UTF16_LE + "program Demo; begin end.".encode("utf-16-le"),
            "UTF-32": codecs.BOM_UTF32_BE + "program Demo; begin end.".encode("utf-32-be"),
            "invalid UTF-8 BOM": codecs.BOM_UTF8 + b"program Demo; begin X:='\xe7'; end.",
            "embedded NUL": b"program Demo; begin end.\0truncated",
            "mixed EOL": b"program Demo;\r\nbegin\nend.\r\n",
            "lone CR": b"program Demo;\rbegin\rend.\r",
            "parse error": b"program Demo;\nbegin\nX := ;\nend.\n",
            "lexer error": b"program Demo;\nbegin\nX := 'missing quote\nend.\n",
        }
        for reason, source in invalid.items():
            with self.subTest(reason=reason):
                self.source.write_bytes(source)
                self.backup.write_bytes(b"previous backup")
                self.run_formatter("-backup", success=False)
                self.assertEqual(self.source.read_bytes(), source)
                self.assertEqual(self.backup.read_bytes(), b"previous backup")

    def test_output_failure_keeps_source(self):
        source = b"program Demo;\nbegin\nValue:=10;\nend.\n"
        self.source.write_bytes(source)
        self.output.mkdir()
        self.run_formatter("-out", self.output, success=False)
        self.assertEqual(self.source.read_bytes(), source)
        self.assertEqual(sorted(self.work.iterdir()), [self.output, self.source])

    def test_backup_failure_keeps_source(self):
        source = b"program Demo;\nbegin\nValue:=10;\nend.\n"
        self.source.write_bytes(source)
        self.backup.mkdir()
        self.run_formatter("-backup", success=False)
        self.assertEqual(self.source.read_bytes(), source)
        self.assertEqual(sorted(self.work.iterdir()), [self.backup, self.source])

    def test_legacy_config_keeps_legacy_output(self):
        self.source.write_bytes(b"program Demo;\r\nbegin\r\nFoo(1,\r\n    2);\r\nend.\r\n")
        self.run_formatter("-out", self.output, config=HERE.parent / "pascal-format.new.cfg")
        self.assertEqual(
            self.output.read_bytes(),
            codecs.BOM_UTF8 + b"program Demo;\nbegin\n  Foo(1,\n  2);\nend.\n",
        )
