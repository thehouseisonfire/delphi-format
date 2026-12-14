"""Run the CLI regression suite with python3 -m unittest discover -s tests."""

import codecs
from contextlib import contextmanager
import ctypes
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import unittest
from xml.etree import ElementTree

from stress_staging import run_stress

HERE = Path(__file__).resolve().parent
BINARY_NAME = "pascal-format.exe" if os.name == "nt" else "pascal-format"
EXECUTABLE = Path(os.environ.get("JCF_EXECUTABLE", HERE.parent / BINARY_NAME)).resolve()
CONFIG = HERE.parent / "pascal-format.conservative.cfg"


def fixture(name, kind):
    return (HERE / "fixtures" / f"{name}.{kind}.pas").read_text(encoding="utf-8")


@contextmanager
def watch_directory_writes(path):
    """Detect staging files even when the formatter cleans them up before exiting."""
    if os.name == "nt":
        from ctypes import wintypes

        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.FindFirstChangeNotificationW.argtypes = (wintypes.LPCWSTR, wintypes.BOOL, wintypes.DWORD)
        kernel.FindFirstChangeNotificationW.restype = wintypes.HANDLE
        kernel.WaitForSingleObject.argtypes = (wintypes.HANDLE, wintypes.DWORD)
        kernel.WaitForSingleObject.restype = wintypes.DWORD
        kernel.FindCloseChangeNotification.argtypes = (wintypes.HANDLE,)
        handle = kernel.FindFirstChangeNotificationW(str(path), False, 0x11)  # File names and last writes
        if handle == ctypes.c_void_p(-1).value:
            raise ctypes.WinError(ctypes.get_last_error())

        def changed():
            event = kernel.WaitForSingleObject(handle, 20)
            if event not in (0, 258):  # WAIT_OBJECT_0 and WAIT_TIMEOUT
                raise ctypes.WinError(ctypes.get_last_error())
            return event == 0

        try:
            yield changed
        finally:
            kernel.FindCloseChangeNotification(handle)
    elif sys.platform == "linux":
        libc = ctypes.CDLL(None, use_errno=True)
        libc.inotify_add_watch.argtypes = (ctypes.c_int, ctypes.c_char_p, ctypes.c_uint32)
        fd = libc.inotify_init1(os.O_CLOEXEC)
        if fd < 0:
            raise OSError(ctypes.get_errno(), "inotify_init1")
        try:
            # IN_CREATE, IN_DELETE, IN_MOVED_TO, IN_MOVED_FROM and IN_CLOSE_WRITE.
            if libc.inotify_add_watch(fd, os.fsencode(path), 0x3C8) < 0:
                raise OSError(ctypes.get_errno(), "inotify_add_watch")
            yield lambda: bool(select.select([fd], [], [], 0)[0])
        finally:
            os.close(fd)
    else:
        yield lambda: False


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

    def test_concurrent_staging_in_shared_directory(self):
        self.assertEqual(
            run_stress(EXECUTABLE, CONFIG, self.work, files_per_mode=100, workers=16),
            {"-inplace": 100, "-backup": 100, "-out": 100},
        )

    def test_integer_and_real_literal_member_selectors(self):
        self.check_fixture("numeric_selectors", newline="\r\n", bom=codecs.BOM_UTF8)

    def test_malformed_numeric_exponents_and_ranges_keep_original(self):
        for expression in (b"1e+", b"1.25e-", b"1. +", b"1..ToString", b"$"):
            with self.subTest(expression=expression):
                source = b"program Numbers; begin Value := " + expression + b"; end.\n"
                self.source.write_bytes(source)
                self.backup.write_bytes(b"original backup")
                result = self.run_formatter("-backup", success=False)
                self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)
                self.assertEqual(self.backup.read_bytes(), b"original backup")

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
        caps.find("Canonical").text = "False"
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

    def test_declaration_group_width_limits_and_continuations(self):
        self.check_fixture("declaration_groups", newline="\r\n", bom=codecs.BOM_UTF8)

    def test_nested_typed_constant_initializer_alignment(self):
        self.check_fixture("constant_initializers")

    def test_default_preserves_slash_comment_text(self):
        self.check_fixture("double_slash")

    def test_default_preserves_windows_1252_slash_comment_text(self):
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
                comments.find("SpaceAfterDoubleSlash").text = str(after)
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
        caps.find("Canonical").text = "False"
        ElementTree.SubElement(caps, "Types").text = "1"
        config_path = self.work / "format.cfg"
        config.write(config_path)

        self.source.write_bytes(b"program Caps;\nvar Text: String;\nbegin\nend.\n")
        self.run_formatter("-inplace", config=config_path)
        self.assertEqual(self.source.read_bytes(), b"program Caps;\nvar Text: string;\nbegin\nend.\n")

    def test_canonical_casing_and_inline_statements(self):
        for encoding, bom in (("cp1252", b""), ("utf-8", codecs.BOM_UTF8)):
            with self.subTest(encoding=encoding):
                self.check_fixture("canonical_caps", encoding, "\r\n", bom)

    def test_check_mode_on_read_only_input_matches_inplace(self):
        data = codecs.BOM_UTF8 + b"PROGRAM CheckMe;\r\nbegin\n  A:=1;\rend."
        self.source.write_bytes(data)
        self.source.chmod(0o444)
        try:
            before = self.source.stat()
            checked = self.run_formatter("-check", success=False)
            self.assertEqual(checked.returncode, 8, checked.stdout)
            self.assertIn(b"Would format", checked.stdout)
            self.assertEqual(self.source.read_bytes(), data)
            self.assertEqual(self.source.stat().st_mtime_ns, before.st_mtime_ns)
            self.assertEqual(self.source.stat().st_mode, before.st_mode)
            self.assertEqual(list(self.work.iterdir()), [self.source])
        finally:
            self.source.chmod(0o644)
        self.run_formatter("-inplace")
        self.run_formatter("-check")

    def test_recursive_check_includes_packages_and_failures_take_precedence(self):
        package = self.work / "CheckPkg.dpk"
        package.write_bytes(b"PACKAGE CheckPkg;\r\nREQUIRES rtl;\r\nEND.\r\n")
        broken = self.work / "Broken.pas"
        broken.write_bytes(codecs.BOM_UTF8 + b"program Broken;\n{\xff}\nbegin end.\n")
        before = {p.name: p.read_bytes() for p in self.work.iterdir()}
        checked = self.run_formatter("-r", "-check", source=self.work, success=False)
        self.assertEqual(checked.returncode, 7, checked.stdout)
        self.assertIn(b"1 would format, 0 unchanged, 0 skipped, 1 failed", checked.stdout)
        self.assertEqual({p.name: p.read_bytes() for p in self.work.iterdir()}, before)
        broken.unlink()
        self.run_formatter("-r", "-inplace", source=self.work)
        self.assertEqual(package.read_bytes(), b"package CheckPkg;\r\nrequires rtl;\r\nend.\r\n")
        self.run_formatter("-r", "-check", source=self.work)
        missing = self.run_formatter("-r", "-check", source=self.work / "missing", success=False)
        self.assertEqual(missing.returncode, 7, missing.stdout)

    def test_unknown_arguments_and_conflicting_check_modes_fail(self):
        data = b"PROGRAM Untouched; begin end.\n"
        self.source.write_bytes(data)
        for options in (("-unknown",), ("-?", "-unknown"), ("-config-extra=x",),
                        ("-config=",), ("-check", "-inplace"), ("-backup", "-check"),
                        ("-check", "-out"), ("-check", "-obfuscate"), ("-check", "-obfuscate", "-clarify"),
                        ("-check", "-r", "-d"), ("-check", "extra.pas")):
            with self.subTest(options=options):
                result = self.run_formatter(*options, success=False)
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertEqual(self.source.read_bytes(), data)
                self.assertEqual(list(self.work.iterdir()), [self.source])
        help_result = subprocess.run([str(EXECUTABLE), "-?"], capture_output=True)
        self.assertEqual(help_result.returncode, 0)
        self.assertIn(b"-check", help_result.stdout)

    def test_check_requires_source_and_reports_configuration_processing_failures(self):
        plain = subprocess.run([str(EXECUTABLE), "-check"], cwd=self.work, capture_output=True)
        self.assertEqual(plain.returncode, 1, plain.stdout)
        self.source.write_bytes(b"PROGRAM Untouched; begin end.\n")
        for contents in (None, b"<CodeFormatSettings>"):
            with self.subTest(contents=contents):
                path = self.work / "config.cfg"
                if contents is not None:
                    path.write_bytes(contents)
                snapshot = {p.name: (p.read_bytes(), p.stat().st_mtime_ns) for p in self.work.iterdir()}
                result = self.run_formatter("-check", config=path, success=False)
                self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                self.assertEqual(
                    {p.name: (p.read_bytes(), p.stat().st_mtime_ns) for p in self.work.iterdir()},
                    snapshot,
                )

    def conditional_config(self, *, symbols="", switches="", target="VER320,MSWINDOWS,WIN32"):
        config = ElementTree.parse(CONFIG)
        options = config.getroot().find("PreProcessor")
        options.find("Enabled").text = "True"
        ElementTree.SubElement(options, "DefinedSymbols").text = ",".join(filter(None, (target, symbols)))
        ElementTree.SubElement(options, "DefinedOptions").text = switches
        path = self.work / "selected.cfg"
        config.write(path)
        return path

    def test_nested_conditional_profiles_keep_inactive_regions_byte_exact(self):
        source = (b"PROGRAM Profile;\r\nvar X: INTEGER;\nbegin\r"
                  b"{$IFDEF DEBUG}\n"
                  b"(*$DEFINE _Chosen*)\r\n"
                  b"{$IFOPT R+}\rX:=1;\n{$ELSE}\r  X  :=  2; //keep\n{$ENDIF}\r\n"
                  b"{$ELSEIF DEFINED(RELEASE) OR FALSE AND TRUE}\r\n"
                  b"{$UNDEF _Chosen}\n  X  :=  3; //caf\xe9\r\n"
                  b"{$ELSE}\n  UNPARSEABLE: = legacy;\r\n{$ENDIF}\n"
                  b"{$IF NOT DEFINED(_Chosen)}\nX:=4;\r\n{$ENDIF}\n"
                  b"END.")
        for symbols, switches, active in (
            ("DEBUG", "R+", ((b"X:=1;", b"  X := 1;"),)),
            ("RELEASE", "R-", ((b"  X  :=  3;", b"  X := 3;"), (b"X:=4;", b"  X := 4;"))),
        ):
            with self.subTest(symbols=symbols):
                cfg = self.conditional_config(symbols=symbols, switches=switches)
                self.source.write_bytes(source)
                expected = source.replace(b"PROGRAM", b"program").replace(b"INTEGER", b"Integer")
                expected = expected.replace(b"END.", b"end.")
                for original_line, formatted_line in active:
                    expected = expected.replace(original_line, formatted_line)
                checked = self.run_formatter("-check", config=cfg, success=False)
                self.assertEqual(checked.returncode, 8, checked.stdout)
                self.assertEqual(self.source.read_bytes(), source)
                self.run_formatter("-inplace", config=cfg)
                self.assertEqual(self.source.read_bytes(), expected)
                self.run_formatter("-check", config=cfg)

    def test_tokyo_compiler_switch_fixture(self):
        config = self.conditional_config()
        self.check_fixture("conditional_switches", newline="\r\n", config=config)

    def test_tokyo_nonboolean_switch_states_and_list_termination(self):
        for arch in ("WIN32", "WIN64"):
            with self.subTest(arch=arch):
                config = self.conditional_config(target=f"VER320,MSWINDOWS,{arch}")
                self.check_fixture("tokyo_ifopt_states", newline="\r\n", config=config)

    def test_ifopt_rejects_unverified_targets_before_staging(self):
        source = (b"program Target;\n{$DEFINE VER320}\n{$R+}\nbegin\n"
                  b"{$IFOPT R+}\nX:=1;\n{$ELSE}\nX:=2;\n{$ENDIF}\nend.")
        for target in ("", "VER185,WIN32", "VER320", "VER320,WIN32,WIN64", "VER320,WIN32,FPC"):
            with self.subTest(target=target):
                self.source.write_bytes(source)
                self.backup.write_bytes(b"existing backup")
                self.output.write_bytes(b"existing output")
                config = self.conditional_config(target=target)
                for mode, args in (("-check", ()), ("-backup", ()), ("-out", (self.output,))):
                    result = self.run_formatter(mode, *args, config=config, success=False)
                    self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                    self.assertIn(b"requires a Delphi 10.2 Tokyo Windows target", result.stdout)
                    self.assertEqual(self.source.read_bytes(), source)
                    self.assertEqual(self.backup.read_bytes(), b"existing backup")
                    self.assertEqual(self.output.read_bytes(), b"existing output")
                    self.assertEqual(set(self.work.iterdir()), {self.source, self.backup, self.output, config})

    def test_malformed_directives_fail_before_any_output(self):
        if os.name == "nt" or sys.platform == "linux":
            with watch_directory_writes(self.work) as changed:
                probe = self.work / "notification-probe"
                probe.touch()
                probe.unlink()
                self.assertTrue(changed(), "Test filesystem must report transient files")
        cases = (
            (b"{$ Z1}", b"{$IFOPT Z+}"),
            (b"(*$ YD*)", b"{$IFOPT Y+}"),
            (b"{$\tA16}", b"{$IFOPT A+}"),
            (b"{$YDidentifier}", b"{$IFOPT Y+}"),
            (b"{$A32,R+}", b"{$IFOPT R+}"),
            (b"{$R+,\tQ-}", b"{$IFOPT R+}"),
            (b"{$RANGECHECKS\r\nON}", b"{$IFOPT R+}"),
            (b"{$RANGECHECKS ONsuffix}", b"{$IFOPT R+}"),
            (b"{$WRITEABLECONST ON+}", b"{$IFOPT J+}"),
            (b"", b"{$ IFOPT R+}"),
            (b"", b"{$IFOPT\nR+}"),
        )
        for target in ("WIN32", "WIN64"):
            config = self.conditional_config(target=f"VER320,MSWINDOWS,{target}",
                                             switches="A1,J-,Q+,R-,Y-,Z1")
            for switch, query in cases:
                self.source.write_bytes(b"program Syntax;\r\nbegin\r\n" + switch + b"\r\n" + query +
                                        b"\r\n  WriteLn( 'yes' );\r\n{$ELSE}\r\n"
                                        b"  WriteLn( 'no' );\r\n{$ENDIF}\r\nend.\r\n")
                self.backup.write_bytes(b"existing backup")
                self.output.write_bytes(b"existing output")
                snapshot = {path.name: path.read_bytes() for path in self.work.iterdir()}
                for mode in (("-check",), ("-inplace",), ("-backup",), ("-out", self.output)):
                    with self.subTest(target=target, switch=switch, query=query, mode=mode[0]):
                        with watch_directory_writes(self.work) as changed:
                            result = self.run_formatter(*mode, config=config, success=False)
                            self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                            self.assertFalse(changed(), "Rejected directive opened a staging file")
                        self.assertEqual({path.name: path.read_bytes() for path in self.work.iterdir()}, snapshot)

    def test_ifopt_uses_observed_initial_setting_not_its_sign(self):
        source = (b"program Initial;\nbegin\n"
                  b"{$IFOPT Y+}\nX:=1;\n{$ELSE}\nX:=2;\n{$ENDIF}\n"
                  b"{$IFOPT Z+}\nX:=3;\n{$ELSE}\nX:=4;\n{$ENDIF}\nend.")
        self.source.write_bytes(source)
        config = self.conditional_config(switches="Y+,Z-")
        self.run_formatter("-inplace", config=config)
        self.assertEqual(self.source.read_bytes(), source.replace(b"X:=2;", b"  X := 2;")
                         .replace(b"X:=3;", b"  X := 3;"))

    def test_unselected_branches_are_opaque(self):
        conditional = (b"{$IFDEF DEBUG}\r  X :=  1; // preserve\r\n"
                       b"(*$IFOPT R+*)\n    X:=2;\r\n(*$ENDIF*)\n"
                       b"{$ELSE}\r\nX:=3;\n{$ENDIF}")
        source = b"PROGRAM Unresolved;\r\nbegin\n" + conditional + b"\rX:=4;\r\nEND."
        self.source.write_bytes(source)
        checked = self.run_formatter("-check", success=False)
        self.assertEqual(checked.returncode, 8)
        self.assertEqual(self.source.read_bytes(), source)
        self.run_formatter("-inplace")
        self.assertEqual(
            self.source.read_bytes(),
            b"program Unresolved;\r\nbegin\n" + conditional + b"\r  X := 4;\r\nend.",
        )
        self.run_formatter("-check")

    def test_active_include_fails_before_overwriting_source_or_backup(self):
        (self.work / "state.inc").write_bytes(b"{$R-}{$DEFINE INCLUDED}\n")
        config = self.conditional_config(switches="R+")
        for directive in (b"{$I state.inc}", b"(*$INCLUDE state.inc*)"):
            with self.subTest(directive=directive):
                original = (b"program IncludeState;\n" + directive + b"\nbegin\n"
                            b"{$IFOPT R+}\nX:=1;\n{$ELSE}\nX:=2;\n{$ENDIF}\nend.")
                self.source.write_bytes(original)
                self.backup.write_bytes(b"original backup")
                for mode in ("-check", "-backup"):
                    result = self.run_formatter(mode, config=config, success=False)
                    self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                    self.assertIn(b"active include", result.stdout + result.stderr)
                    self.assertEqual(self.source.read_bytes(), original)
                    self.assertEqual(self.backup.read_bytes(), b"original backup")

    def test_inactive_include_does_not_change_the_selected_state(self):
        source = (b"program InactiveInclude;\n{$I-}\nbegin\n"
                  b"{$IFDEF NEVER}\n{$I missing.inc}\nX:=9;\n{$ENDIF}\n"
                  b"{$IFOPT I-}\nX:=1;\n{$ELSE}\nX:=2;\n{$ENDIF}\nend.")
        self.source.write_bytes(source)
        config = self.conditional_config()
        self.run_formatter("-inplace", config=config)
        self.assertEqual(self.source.read_bytes(), source.replace(b"X:=1;", b"  X := 1;"))
        self.run_formatter("-check", config=config)

    def test_unmodelled_option_state_cannot_select_a_branch(self):
        cases = (b"{$R-, Q+}", b"{$PUSHOPT}", b"{$A3}", b"{$ALIGN 3}", b"{$MYSTERYSWITCH ON}")
        config = self.conditional_config(switches="R+,A+,Q-")
        for directive in cases:
            with self.subTest(directive=directive):
                source = (b"program OptionState;\n" + directive + b"\nbegin\n"
                          b"{$IFOPT A+}\nX:=1;\n{$ELSE}\nX:=2;\n{$ENDIF}\nend.")
                self.source.write_bytes(source)
                result = self.run_formatter("-check", config=config, success=False)
                self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)

    def test_conditional_symbols_and_options_do_not_leak_from_inactive_code(self):
        source = (b"program Switches;\nvar X: Integer;\nbegin\n"
                  b"{$DEFINE KEEP}\n{$R+}\n"
                  b"{$IFDEF NEVER}\n{$DEFINE LEAK}\n{$UNDEF KEEP}\n(*$R-*)\n{$ENDIF}\n"
                  b"{$IF DEFINED(KEEP) AND NOT DEFINED(LEAK)}\n"
                  b"(*$IFOPT r+*)\nX:=1;\n(*$ELSE*)\nX:=2;\n(*$IFEND*)\n"
                  b"{$ELSE}\nX:=3;\n{$ENDIF}\nend.\n")
        self.source.write_bytes(source)
        config = self.conditional_config(symbols="DEBUG", switches="R-")
        self.run_formatter("-inplace", config=config)
        self.assertEqual(self.source.read_bytes(), source.replace(b"X:=1;", b"  X := 1;"))
        self.run_formatter("-check", config=config)

    def test_malformed_active_conditional_symbols_fail_safely(self):
        config = self.conditional_config()
        for directive in (b"IFDEF", b"IFNDEF ?", b"DEFINE 1Missing", b"UNDEF NAME EXTRA"):
            with self.subTest(directive=directive):
                source = b"program BadSymbol;\n{$" + directive + b"}\nbegin end.\n"
                self.source.write_bytes(source)
                result = self.run_formatter("-check", config=config, success=False)
                self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                self.assertIn(b"conditional compilation symbol", result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)

    def test_ifopt_requires_a_known_option_state(self):
        source = b"program Switch;\n{$IFOPT R+}\nbegin end.\n{$ELSE}\nbegin end.\n{$ENDIF}\n"
        self.source.write_bytes(source)
        for switches in ("", "R+,R-"):
            with self.subTest(switches=switches):
                config = self.conditional_config(switches=switches)
                result = self.run_formatter("-check", config=config, success=False)
                self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                self.assertIn(b"Set exactly one compiler option state", result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)

    def test_conditional_precedence_uses_pascal_operator_order(self):
        source = (b"program Precedence;\nbegin\n"
                  b"{$IF FALSE AND FALSE OR TRUE}\nX:=1;\n{$ELSE}\nX:=2;\n{$ENDIF}\nend.\n")
        self.source.write_bytes(source)
        config = self.conditional_config()
        self.run_formatter("-inplace", config=config)
        self.assertEqual(self.source.read_bytes(), source.replace(b"X:=1;", b"  X := 1;"))
        self.run_formatter("-check", config=config)

    def test_unsupported_active_condition_fails_without_guessing_or_writing(self):
        config = self.conditional_config()
        for expr in (b"CompilerVersion >= 32.0", b"Declared(Framework)", b"defined(", b""):
            with self.subTest(expr=expr):
                source = b"program Unknown;\n{$IF " + expr + b"}\nbegin\nend.\n{$IFEND}\n"
                self.source.write_bytes(source)
                self.backup.write_bytes(b"original backup")
                for mode in ("-check", "-backup"):
                    result = self.run_formatter(mode, config=config, success=False)
                    self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                    self.assertNotIn(b"Access violation", result.stdout + result.stderr)
                    self.assertEqual(self.source.read_bytes(), source)
                    self.assertEqual(self.backup.read_bytes(), b"original backup")

    def test_conditional_program_header_requires_a_selected_branch(self):
        data = (b"{$DEFINE VCL}\r\n{$IFDEF VCL}\n"
                b"PROGRAM\r\n{$ELSE}\nLIBRARY\r\n{$ENDIF}\n"
                b"Demo;\r\nBEGIN\nEND.")
        self.source.write_bytes(data)
        unselected = self.run_formatter("-check", success=False)
        self.assertEqual(unselected.returncode, 7, unselected.stdout)
        self.assertEqual(self.source.read_bytes(), data)
        config = ElementTree.parse(CONFIG)
        config.getroot().find("PreProcessor/Enabled").text = "True"
        path = self.work / "selected.cfg"
        config.write(path)
        self.run_formatter("-inplace", config=path)
        self.assertEqual(self.source.read_bytes(),
                         data.replace(b"PROGRAM", b"program").replace(b"BEGIN", b"begin")
                             .replace(b"END.", b"end."))
        self.run_formatter("-check", config=path)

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

    @unittest.skipUnless(os.name == "posix" and hasattr(os, "setxattr"), "Requires Linux inotify")
    def test_concurrent_source_or_destination_edits_are_detected(self):
        import ctypes
        import select

        libc = ctypes.CDLL(None, use_errno=True)
        libc.inotify_add_watch.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_uint32]
        source = b"program Edited; var Value: Integer; begin\n" + b"Value:=1234;\n" * 6000 + b"end.\n"
        edit = b"external update"
        for edited in (self.source, self.output):
            with self.subTest(edited=edited):
                self.source.write_bytes(source)
                self.output.write_bytes(b"old output")
                descriptor = libc.inotify_init1(os.O_CLOEXEC)
                self.assertGreaterEqual(descriptor, 0)
                try:
                    self.assertGreaterEqual(libc.inotify_add_watch(
                        descriptor, os.fsencode(self.source), 0x10), 0)  # IN_CLOSE_NOWRITE
                    args = [str(EXECUTABLE), f"-config={CONFIG}", "-out", self.output, self.source]
                    with subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
                        try:
                            self.assertTrue(select.select([descriptor], [], [], 10)[0])
                            os.read(descriptor, 4096)
                            edited.write_bytes(edit)
                            stdout, stderr = process.communicate(timeout=30)
                        finally:
                            if process.poll() is None:
                                process.kill()
                    self.assertEqual(process.returncode, 7, stdout + stderr)
                    self.assertIn(b"changed during formatting", stdout + stderr)
                finally:
                    os.close(descriptor)
                self.assertEqual(edited.read_bytes(), edit)
                other = self.source if edited == self.output else self.output
                self.assertEqual(other.read_bytes(), source if other == self.source else b"old output")
                self.assertEqual(set(self.work.iterdir()), {self.source, self.output})

    @unittest.skipUnless(os.name == "posix", "Requires POSIX file size limits")
    def test_staging_write_failure_removes_owned_partial_file(self):
        import resource
        import signal

        def limit_file_size():
            signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
            resource.setrlimit(resource.RLIMIT_FSIZE, (32, 32))

        source = b"PROGRAM ShortWrite; begin Text:='" + b"x" * 256 + b"'; end."
        for mode in ("-inplace", "-backup", "-out"):
            with self.subTest(mode=mode):
                self.source.write_bytes(source)
                self.backup.write_bytes(b"old backup")
                self.output.write_bytes(b"old output")
                args = [str(EXECUTABLE), f"-config={CONFIG}", mode]
                if mode == "-out":
                    args.append(str(self.output))
                result = subprocess.run([*args, str(self.source)], capture_output=True, timeout=20,
                                        preexec_fn=limit_file_size)
                self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
                self.assertEqual(self.source.read_bytes(), source)
                self.assertEqual(self.backup.read_bytes(), b"old backup")
                self.assertEqual(self.output.read_bytes(), b"old output")
                self.assertEqual(set(self.work.iterdir()), {self.source, self.backup, self.output})

    @unittest.skipUnless(hasattr(os, "setxattr"), "Requires Linux extended attributes")
    def test_linux_metadata_contract(self):
        source = b"PROGRAM Metadata; begin end.\n"
        self.source.write_bytes(source)
        self.source.chmod(0o640)
        try:
            os.setxattr(self.source, "user.formatter_test", b"original")
        except OSError as exc:
            self.skipTest(f"Test volume does not support user xattrs: {exc}")
        self.assertEqual(self.run_formatter("-check", success=False).returncode, 8)
        self.assertEqual(os.getxattr(self.source, "user.formatter_test"), b"original")
        self.run_formatter("-out", self.output)
        self.assertEqual(os.getxattr(self.source, "user.formatter_test"), b"original")
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o640)
        self.assertNotIn("user.formatter_test", os.listxattr(self.output))
        self.run_formatter("-backup")
        self.assertEqual(self.backup.read_bytes(), source)
        for path in (self.source, self.backup):
            self.assertEqual(path.stat().st_mode & 0o777, 0o640)
            self.assertNotIn("user.formatter_test", os.listxattr(path))

    @unittest.skipUnless(os.name == "nt", "Requires NTFS alternate data streams")
    def test_windows_metadata_contract(self):
        source = b"PROGRAM Metadata; begin end.\r\n"
        self.source.write_bytes(source)
        stream = Path(str(self.source) + ":formatter_test")
        try:
            stream.write_bytes(b"alternate data")
        except OSError as exc:
            self.skipTest(f"Test volume does not support alternate streams: {exc}")
        self.assertEqual(self.run_formatter("-check", success=False).returncode, 8)
        self.assertEqual(stream.read_bytes(), b"alternate data")
        self.run_formatter("-out", self.output)
        with self.assertRaises(FileNotFoundError):
            Path(str(self.output) + ":formatter_test").read_bytes()
        self.assertEqual(stream.read_bytes(), b"alternate data")
        self.run_formatter("-backup")
        self.assertEqual(self.backup.read_bytes(), source)
        with self.assertRaises(FileNotFoundError):
            stream.read_bytes()
        with self.assertRaises(FileNotFoundError):
            Path(str(self.backup) + ":formatter_test").read_bytes()

    def test_existing_output_is_replaced_and_source_is_unchanged(self):
        source = codecs.BOM_UTF8 + b"PROGRAM Replace;\r\nbegin\rX:=10;\nend."
        expected = source.replace(b"PROGRAM", b"program").replace(b"X:=", b"  X := ")
        self.source.write_bytes(source)
        self.output.write_bytes(b"old output")
        self.run_formatter("-out", self.output)
        self.assertEqual(self.source.read_bytes(), source)
        self.assertEqual(self.output.read_bytes(), expected)
        self.assertEqual(sorted(self.work.iterdir()), [self.output, self.source])

    @unittest.skipUnless(os.name == "nt", "Requires Windows share modes")
    def test_windows_open_source_cannot_be_replaced_but_can_be_checked(self):
        import ctypes
        from ctypes import wintypes
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        create_file = kernel.CreateFileW
        create_file.argtypes = [
            wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID,
            wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE,
        ]
        create_file.restype = wintypes.HANDLE
        kernel.CloseHandle.argtypes = [wintypes.HANDLE]
        original = b"PROGRAM Locked; begin end.\r\n"
        self.source.write_bytes(original)
        # Allow other handles to read the source. Deny writes and deletion.
        handle = create_file(str(self.source), 0x80000000, 1, None, 3, 0x80, None)
        self.assertNotEqual(handle, ctypes.c_void_p(-1).value, ctypes.get_last_error())
        try:
            result = self.run_formatter("-check", success=False)
            self.assertEqual(result.returncode, 8, result.stdout + result.stderr)
            result = self.run_formatter("-inplace", success=False)
            self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
            self.assertEqual(list(self.work.iterdir()), [self.source])
            self.assertEqual(self.source.read_bytes(), original)
        finally:
            kernel.CloseHandle(handle)
        self.run_formatter("-inplace")
        self.run_formatter("-check")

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

    def test_recursive_batch_skips_links_and_hidden_entries(self):
        valid = b"program Batch;\nbegin\n  Value := 10;\nend.\n"
        self.source.write_bytes(valid)
        cycle = self.work / "cycle"
        metadata = self.work / ".git"
        metadata.mkdir()
        original = b"program Metadata;\nbegin\nValue:=10;\nend.\n"
        (metadata / "data.pas").write_bytes(original)
        skipped = 3
        if os.name == "nt":
            subprocess.run(["cmd.exe", "/d", "/c", "mklink", "/J", str(cycle), str(self.work)],
                           check=True, capture_output=True)
            self.addCleanup(cycle.rmdir)
            subprocess.run(["attrib.exe", "+h", str(metadata)], check=True, capture_output=True)
            skipped = 2
        else:
            (self.work / "alias.pas").symlink_to(self.source)
            cycle.symlink_to(self.work, target_is_directory=True)
        result = self.run_formatter("-r", "-inplace", source=self.work)
        summary = f"Files: 0 formatted, 1 unchanged, {skipped} skipped, 0 failed".encode()
        self.assertIn(summary, result.stdout + result.stderr)
        self.assertTrue(cycle.is_dir())
        self.assertEqual((metadata / "data.pas").read_bytes(), original)

    def test_legacy_config_keeps_legacy_output(self):
        self.source.write_bytes(b"program Demo;\r\nbegin\r\nFoo(1,\r\n    2);\r\nend.\r\n")
        self.run_formatter("-out", self.output, config=HERE.parent / "pascal-format.new.cfg")
        self.assertEqual(
            self.output.read_bytes(),
            codecs.BOM_UTF8 + b"program Demo;\nbegin\n  Foo(1,\n  2);\nend.\n",
        )
