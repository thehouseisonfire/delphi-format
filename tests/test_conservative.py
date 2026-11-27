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

    def run_formatter(self, *options, config=CONFIG, success=True, source=None):
        result = subprocess.run(
            [str(EXECUTABLE), f"-config={config}", *map(str, options), str(self.source if source is None else source)],
            cwd=self.work,
            capture_output=True,
            check=False,
            timeout=20,
        )
        if success:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0)
        return result

    def check_fixture(self, name, encoding="utf-8", newline="\n", bom=b"", *, config=CONFIG, preamble=""):
        source, expected = (
            bom + (preamble + fixture(name, kind)).replace("\n", newline).encode(encoding)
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

    def test_consecutive_attribute_groups(self):
        self.check_fixture("attribute_groups", newline="\r\n", bom=codecs.BOM_UTF8)

    def test_incomplete_attribute_groups_preserve_source(self):
        for text in (b"[Tag(1)", b"[Tag(1)] [Tag(2)", b"[Tag((1)] TBad = Integer; begin end.",
                     b"[Tag([1, 2)] TBad = Integer; begin end."):
            with self.subTest(text=text):
                source = b"program Demo;\ntype\n  TGood = Integer;\n  " + text + b"\n"
                self.source.write_bytes(source)
                result = self.run_formatter("-inplace", success=False)
                self.assertIn(b"Unterminated attribute group", result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)

    def test_escaped_identifiers_preserve_source_bytes(self):
        for encoding, bom in (("cp1252", b""), ("utf-8", codecs.BOM_UTF8)):
            with self.subTest(encoding=encoding):
                self.check_fixture("escaped_identifiers", encoding, "\r\n", bom)

    def test_escaped_identifiers_keep_case_with_keyword_casing_enabled(self):
        config = ElementTree.parse(CONFIG)
        caps = config.getroot().find("Capitalisation")
        caps.find("Enabled").text = "True"
        for option in ("ReservedWords", "Types", "Operators"):
            ElementTree.SubElement(caps, option).text = "1"
        config_path = self.work / "caps.cfg"
        config.write(config_path)
        self.source.write_bytes(b"PROGRAM Caps; VAR &BeGiN: INTEGER; BEGIN &BeGiN:=1; END.\n")
        self.run_formatter("-inplace", config=config_path)
        self.assertEqual(self.source.read_bytes(), b"program Caps; var &BeGiN: integer; begin &BeGiN := 1; end.\n")

    def test_escape_requires_an_adjacent_identifier(self):
        for expression in (b"& Plain", b"&{gap}Plain", b"&\nPlain", b"&"):
            with self.subTest(expression=expression):
                source = b"program Demo; var Plain: Integer; begin Plain := " + expression + b"; end.\n"
                self.source.write_bytes(source)
                result = self.run_formatter("-inplace", success=False)
                self.assertNotIn(b"AccessViolation", result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)

    def test_numeric_ampersand_keeps_the_existing_parser_behavior(self):
        source = b"program Demo; const Value = &17; begin end.\n"
        self.source.write_bytes(source)
        self.run_formatter("-inplace", success=False)
        self.assertEqual(self.source.read_bytes(), source)

    def test_ampersand_in_assembler_operands(self):
        for operand in (b"&Plain", b"& Plain"):
            with self.subTest(operand=operand):
                source = b"program Demo;\nvar Plain: Integer;\nbegin\n  asm\n    mov eax, " + operand + b"\n  end;\nend.\n"
                self.source.write_bytes(source)
                self.run_formatter("-inplace")
                self.assertIn(b"eax, " + operand + b"\n", self.source.read_bytes())
                formatted = self.source.read_bytes()
                self.run_formatter("-inplace")
                self.assertEqual(self.source.read_bytes(), formatted)

    def test_asm_unary_plus_in_signed_and_nested_offsets(self):
        self.check_fixture("asm_unary_plus", newline="\r\n")

    def test_asm_unary_plus_requires_an_operand(self):
        source = b"program Demo;\nbegin\n  asm\n    mov eax, [ebx + (+)]\n  end;\nend.\n"
        self.source.write_bytes(source)
        result = self.run_formatter("-inplace", success=False)
        self.assertNotIn(b"AccessViolation", result.stdout + result.stderr)
        self.assertEqual(self.source.read_bytes(), source)

    def test_obfuscation_preserves_escaped_identifier_case_and_word_boundaries(self):
        self.source.write_bytes(
            b"program Demo; var Plain: Integer; begin asm mov eax, &Plain end; end.\n"
        )
        self.run_formatter("-obfuscate", "-inplace", config=HERE.parent / "pascal-format.cfg")
        self.assertIn(b"eax, &Plain end", self.source.read_bytes())

    def test_parameterless_anonymous_procedures(self):
        self.check_fixture("anonymous_procedures")

    def test_invalid_parameterless_anonymous_procedures(self):
        for expression in ("procedure Named begin end", "function begin end", "procedure var V: Integer"):
            with self.subTest(expression=expression):
                source = f"program Demo; begin Run({expression}); end.\n".encode()
                self.source.write_bytes(source)
                result = self.run_formatter("-inplace", success=False)
                self.assertNotIn(b"AccessViolation", result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)

    def test_class_var_sections_before_properties(self):
        self.check_fixture("class_var_boundaries")

    def test_variable_sections_still_require_field_declarations(self):
        for text in ("class var Field Integer;", "var Field: Integer property X: Integer read Field;"):
            with self.subTest(text=text):
                source = f"program Demo; type TDemo = class {text} end; begin end.\n".encode()
                self.source.write_bytes(source)
                self.run_formatter("-inplace", success=False)
                self.assertEqual(self.source.read_bytes(), source)

    def test_class_destructor_declarations_and_qualified_implementations(self):
        self.check_fixture("class_destructors")

    def test_unqualified_class_destructor_implementation_preserves_source(self):
        source = b"program Demo; class destructor UnInitialize; begin end; begin end.\r\n"
        self.source.write_bytes(source)
        result = self.run_formatter("-inplace", success=False)
        self.assertNotIn(b"AccessViolation", result.stdout + result.stderr)
        self.assertEqual(self.source.read_bytes(), source)

    def test_record_helpers_and_contextual_helper_identifiers(self):
        self.check_fixture("record_helpers")

    def test_malformed_record_helpers(self):
        for text in ("record helper for end", "record helper(TBase) TRec end", "record Helper Integer end"):
            with self.subTest(text=text):
                source = f"program Demo; type TDemo = {text}; begin end.\n".encode()
                self.source.write_bytes(source)
                self.run_formatter("-inplace", success=False)
                self.assertEqual(self.source.read_bytes(), source)

    def test_accented_identifiers_preserve_raw_bytes_and_case(self):
        cases = (
            ("cp1252", b"", ""),
            ("utf-8", codecs.BOM_UTF8, ""),
            ("utf-8", b"", "{$CODEPAGE UTF8}\n"),
            ("utf-8", b"", "(*$CODEPAGE 65001*)\n"),
        )
        for encoding, bom, preamble in cases:
            with self.subTest(encoding=encoding, bom=bom, preamble=preamble):
                self.check_fixture("accented_identifiers", encoding, "\r\n", bom, preamble=preamble)

    def test_utf8_identifier_character_categories(self):
        source = codecs.BOM_UTF8 + "program Demo;\nvar Άλφα٢, e\u0301: Integer;\nbegin\n  Άλφα٢:=e\u0301;\nend.\n".encode()
        expected = source.replace(b":=", b" := ")
        self.source.write_bytes(source)
        self.run_formatter("-inplace")
        self.assertEqual(self.source.read_bytes(), expected)
        self.run_formatter("-inplace")
        self.assertEqual(self.source.read_bytes(), expected)

    def test_nonletters_do_not_become_identifier_characters(self):
        cases = (
            ("cp1252", b"", "X€"),
            ("cp1252", b"", "X\u00a0"),
            ("cp1252", b"", "X²"),
            ("utf-8", codecs.BOM_UTF8, "X—"),
            ("utf-8", codecs.BOM_UTF8, "X×"),
            ("utf-8", codecs.BOM_UTF8, "X\u2003"),
            ("utf-8", codecs.BOM_UTF8, "٢X"),
        )
        for encoding, bom, text in cases:
            with self.subTest(text=text):
                source = bom + f"program Demo; var {text}: Integer; begin end.\n".encode(encoding)
                self.source.write_bytes(source)
                self.run_formatter("-inplace", success=False)
                self.assertEqual(self.source.read_bytes(), source)

    def test_code_page_is_explicit_and_ambiguous_declarations_fail(self):
        config = self.work / "unknown-code-page.cfg"
        config.write_text(CONFIG.read_text().replace("<BomlessCodePage>1252</BomlessCodePage>", ""))
        fixture_bytes = fixture("accented_identifiers", "input").encode("cp1252")
        self.source.write_bytes(fixture_bytes)
        self.run_formatter("-inplace", config=config, success=False)
        self.assertEqual(self.source.read_bytes(), fixture_bytes)
        self.check_fixture("accented_identifiers", "cp1252", config=config, preamble="{$CODEPAGE 1252}\n")

        cases = (
            (b"{$CODEPAGE 1251}\n" + fixture_bytes, b"Unsupported source code page"),
            (b"{$CODEPAGE UTF8}\n" + fixture_bytes, b"Invalid UTF-8"),
            (b"{$IFDEF Unknown}{$CODEPAGE UTF8}{$ENDIF}\n" + fixture_bytes, b"Conditional source code page"),
            (b"(*$IF(Defined(Unknown))*)(*$CODEPAGE UTF8*)(*$IFEND*)\n" + fixture_bytes,
             b"Conditional source code page"),
            (fixture_bytes + b"{$CODEPAGE UTF8}\n", b"late source code page"),
            (b"{$CODEPAGE UTF8}{$CODEPAGE 1252}\n" + fixture_bytes, b"Conflicting"),
        )
        for source, reason in cases:
            with self.subTest(reason=reason):
                self.source.write_bytes(source)
                result = self.run_formatter("-inplace", success=False)
                self.assertIn(reason, result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)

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

    def test_bare_inherited_expression_boundaries(self):
        self.check_fixture("bare_inherited")

    def test_invalid_inherited_expressions_preserve_source(self):
        for expression in (b"inherited()", b"inherited(False)", b"inherited & End", b"inherited Other(]", b"inherited +"):
            with self.subTest(expression=expression):
                source = b"program Demo; begin Value := " + expression + b"; end.\r\n"
                self.source.write_bytes(source)
                result = self.run_formatter("-inplace", success=False)
                self.assertNotIn(b"AccessViolation", result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)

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

    def test_opening_brace_inside_delphi_comment(self):
        for encoding, newline, bom in (
            ("cp1252", "\r\n", b""),
            ("utf-8", "\n", b""),
            ("utf-8", "\r\n", codecs.BOM_UTF8),
        ):
            with self.subTest(encoding=encoding, newline=newline, bom=bom):
                self.check_fixture("delphi_brace_comment", encoding, newline, bom)

    def test_no_code_reports_parse_error_without_dumping_a_missing_tree(self):
        source = b"{ Only a comment }\r\n"
        self.source.write_bytes(source)
        result = self.run_formatter("-inplace", success=False)
        self.assertIn(b"TEParseError  No source to parse", result.stdout + result.stderr)
        self.assertNotIn(b"Access violation", result.stdout + result.stderr)
        self.assertEqual(self.source.read_bytes(), source)
        self.assertEqual(list(self.work.iterdir()), [self.source])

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
            "overlong UTF-8": codecs.BOM_UTF8 + b"program Demo; begin end.{\xc0\x80}",
            "UTF-8 surrogate": codecs.BOM_UTF8 + b"program Demo; begin end.{\xed\xa0\x80}",
            "out-of-range UTF-8": codecs.BOM_UTF8 + b"program Demo; begin end.{\xf4\x90\x80\x80}",
            "embedded NUL": b"program Demo; begin end.\0truncated",
            "parse error": b"program Demo;\nbegin\nX := ;\nend.\n",
            "lexer error": b"program Demo;\nbegin\nX := 'missing quote\nend.\n",
            "unterminated brace comment": b"program Demo;\nbegin\nend.\n{unfinished",
            "unterminated parenthesis-star comment": b"program Demo;\nbegin\nend.\n(*unfinished",
        }
        for reason, source in invalid.items():
            with self.subTest(reason=reason):
                self.source.write_bytes(source)
                self.backup.write_bytes(b"previous backup")
                self.run_formatter("-backup", success=False)
                self.assertEqual(self.source.read_bytes(), source)
                self.assertEqual(self.backup.read_bytes(), b"previous backup")

    def test_mixed_line_endings_preserve_every_boundary_and_bom(self):
        cases = (
            (b"", "cp1252", "\r"),
            (codecs.BOM_UTF8, "utf-8", "\r\n"),
            (b"", "cp1252", "\r\n"),
        )
        for bom, encoding, eol in cases:
            with self.subTest(bom=bom, eol=eol):
                text = f"program Demo;{eol}{{Olá\r comment\n tail}}\nbegin\r\n\r  Ação:='Preço';\rend."
                source = bom + text.encode(encoding)
                expected = bom + text.replace(":=", " := ").encode(encoding)
                self.source.write_bytes(source)
                self.run_formatter("-backup")
                self.assertEqual(self.backup.read_bytes(), source)
                self.assertEqual(self.source.read_bytes(), expected)
                stat = self.source.stat()
                self.run_formatter("-inplace")
                self.assertEqual(self.source.read_bytes(), expected)
                self.assertEqual(self.source.stat().st_mtime_ns, stat.st_mtime_ns)

    def test_lone_cr_is_preserved(self):
        self.check_fixture("accented_identifiers", "cp1252", "\r")

    def test_mixed_endings_are_rejected_when_wrapping_is_enabled(self):
        config = self.work / "wrapping.cfg"
        config.write_text(CONFIG.read_text().replace(
            "<PreserveLineBreaks>True</PreserveLineBreaks>",
            "<PreserveLineBreaks>False</PreserveLineBreaks>",
        ))
        for source, reason in (
            (b"program Demo;\r\nbegin\nend.\r\n", b"Mixed line endings"),
            (b"program Demo;\rbegin\rend.\r", b"Unsupported CR line ending"),
        ):
            with self.subTest(reason=reason):
                self.source.write_bytes(source)
                result = self.run_formatter("-inplace", config=config, success=False)
                self.assertIn(reason, result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)

    def test_mixed_endings_report_physical_line_numbers(self):
        source = b"program Demo;\n\r\n{outer\r first\n last}\r\nbegin\rX := ;\nend."
        self.source.write_bytes(source)
        result = self.run_formatter("-inplace", success=False)
        self.assertIn(b"(7:6)", result.stdout + result.stderr)
        self.assertEqual(self.source.read_bytes(), source)

    def test_newline_merge_is_rejected_before_writing(self):
        # Removing trailing spaces here would merge the bare CR and LF.
        source = b"program Demo;\rbegin\r   \nValue:=1;\rend.\n"
        self.source.write_bytes(source)
        self.backup.write_bytes(b"previous backup")
        result = self.run_formatter("-backup", success=False)
        self.assertIn(b"changed the source line-ending sequence", result.stdout + result.stderr)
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

    def test_recursive_batch_continues_after_each_kind_of_file_failure(self):
        nested = self.work / "nested"
        nested.mkdir()
        valid = b"program Batch;\r\nbegin\r\nValue:=10;\r\nend.\r\n"
        expected = b"program Batch;\r\nbegin\r\n  Value := 10;\r\nend.\r\n"
        (nested / "valid.pas").write_bytes(valid)
        (nested / "unchanged.pas").write_bytes(expected)
        unchanged_time = (nested / "unchanged.pas").stat().st_mtime_ns
        (self.work / "write_failure.bak.pas").mkdir()
        skipped = {"notes.txt": b"Notes", "existing.bak.pas": valid, "existing.fmt.pas": valid}
        failures = {
            "lex.pas": (b"program Bad;\nbegin\nX:='unterminated", "Unterminated string"),
            "parse.pas": (b"program Bad;\nbegin\nX := ;\nend.\n", "unexpected token in factor"),
            "truncated.pas": (b"program Bad;\nbegin\nX:=1;\nend\n", "Unexpected end of file"),
            "format.pas": (
                b"program Batch;\nbegin\n//jcf:format=bogus\nX:=1;\nend.\n",
                "cannot be parsed to either on or off",
            ),
            "encoding.pas": (codecs.BOM_UTF8 + b"\xff", "Invalid UTF-8"),
            "empty.pas": (b"", "is empty"),
            "write_failure.pas": (valid, "Output is not a regular file" if os.name != "nt" else ""),
        }
        for name, data in skipped.items():
            (self.work / name).write_bytes(data)
        for name, (data, _) in failures.items():
            (self.work / name).write_bytes(data)

        result = self.run_formatter("-r", "-backup", source=self.work, success=False)
        log = (result.stdout + result.stderr).decode("utf-8", errors="replace")
        summary = "Files: 1 formatted, 1 unchanged, 3 skipped, 7 failed"
        self.assertIn(summary, log)
        for name, (data, reason) in failures.items():
            path = self.work / name
            self.assertEqual(path.read_bytes(), data)
            diagnostic = next(line for line in log.splitlines()
                              if line.startswith(f"[Error] {path}:"))
            self.assertIn(reason, diagnostic)
            self.assertLess(log.index(diagnostic), log.index(f"Formatting file {nested / 'valid.pas'}"))
        self.assertNotIn("Access violation", log)
        for name, data in skipped.items():
            self.assertEqual((self.work / name).read_bytes(), data)
        self.assertEqual((nested / "valid.pas").read_bytes(), expected)
        self.assertEqual((nested / "valid.bak.pas").read_bytes(), valid)
        self.assertEqual((nested / "unchanged.pas").stat().st_mtime_ns, unchanged_time)
        self.assertFalse(list(self.work.rglob("*.fmt.txt")))

    def test_missing_conditional_terminator_is_a_controlled_batch_failure(self):
        config = ElementTree.parse(CONFIG)
        config.getroot().find("PreProcessor/Enabled").text = "True"
        config_path = self.work / "preprocessing.cfg"
        config.write(config_path)

        nested = self.work / "nested"
        nested.mkdir()
        original = b"program Malformed;\n{$IFDEF NEVER}\n{$IFDEF ALSO}\n{$ENDIF}\nbegin\nend.\n"
        self.source.write_bytes(original)
        next_file = nested / "valid.pas"
        next_file.write_bytes(b"program Valid;\nbegin\nX:=1;\nend.\n")

        result = self.run_formatter("-r", "-inplace", config=config_path, source=self.work, success=False)
        log = result.stdout + result.stderr
        self.assertIn(f"[Error] {self.source}:".encode(), log)
        self.assertIn(b"Missing conditional compilation terminator at end of file", log)
        self.assertIn(b"$ENDIF", log)
        self.assertNotIn(b"Access violation", log)
        self.assertIn(b"Files: 1 formatted, 0 unchanged, 1 skipped, 1 failed", log)
        self.assertEqual(self.source.read_bytes(), original)
        self.assertEqual(next_file.read_bytes(), b"program Valid;\nbegin\n  X := 1;\nend.\n")

    @unittest.skipIf(os.name == "nt", "The Windows test runner may lack symlink privileges")
    def test_recursive_batch_skips_symlinks_and_hidden_entries(self):
        valid = b"program Batch;\nbegin\n  Value := 10;\nend.\n"
        self.source.write_bytes(valid)
        (self.work / "alias.pas").symlink_to(self.source)
        (self.work / "cycle").symlink_to(self.work, target_is_directory=True)
        metadata = self.work / ".git"
        metadata.mkdir()
        original = b"program Metadata;\nbegin\nValue:=10;\nend.\n"
        (metadata / "data.pas").write_bytes(original)

        result = self.run_formatter("-r", "-inplace", source=self.work)
        self.assertIn(b"Files: 0 formatted, 1 unchanged, 3 skipped, 0 failed", result.stdout + result.stderr)
        self.assertTrue((self.work / "alias.pas").is_symlink())
        self.assertTrue((self.work / "cycle").is_symlink())
        self.assertEqual((metadata / "data.pas").read_bytes(), original)

    def test_legacy_config_keeps_legacy_output(self):
        self.source.write_bytes(b"program Demo;\r\nbegin\r\nFoo(1,\r\n    2);\r\nend.\r\n")
        self.run_formatter("-out", self.output, config=HERE.parent / "pascal-format.new.cfg")
        self.assertEqual(
            self.output.read_bytes(),
            codecs.BOM_UTF8 + b"program Demo;\nbegin\n  Foo(1,\n  2);\nend.\n",
        )
