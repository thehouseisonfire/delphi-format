# Validation report

## Scope

The release formatter was tested on Linux with Free Pascal 3.2.2 against a writable, disposable copy of the Retaguarda Pascal corpus. The corpus includes application files, generated sources, third-party code, and duplicate copies. Counts refer to entries seen by the formatter, including skips. All comparisons used the conservative profile with conditional preprocessing disabled.

The cumulative code review used the tracked Quadroid upstream revision `4d3a7bf`. The final formatter changes are in `e1c1c8f` and `df6515d`.

## Corpus results

| Run | Formatted | Unchanged | Skipped | Failed |
| --- | ---: | ---: | ---: | ---: |
| Fresh batch-safety baseline, before the five parser and preservation stages | 1,654 | 328 | 6 | 222 |
| Fresh baseline at `7dc8213` | 1,724 | 329 | 6 | 151 |
| Final release, fresh copy | 1,825 | 329 | 6 | 50 |
| Final release, second pass | 0 | 2,154 | 6 | 50 |

The last two syntax changes recovered 99 `tbgwebcharts` files blocked by escaped identifiers and the two copies of `UGERPA013.pas` blocked by bare `inherited`. No previously successful file became a failure. One previously successful file, the RichTextEditor sample’s `frmMain.pas`, now retains its original `.&Div` spelling at two call sites. The earlier output inserted a space between the ampersand and the name.

The audit verified code token bytes and physical line positions, string and directive text, BOM status, and the exact newline sequence for all 1,825 rewritten files. The configured separator after ordinary `//` was the expected comment-text exception. All 50 failed files retained their original bytes. There were no access violations. Second-pass file hashes matched the first-pass output and both final runs returned exit code `7` for the remaining conversion errors.

## Remaining failures

| Category | Count | Observed cause |
| --- | ---: | --- |
| Unsupported conditional compilation | 32 | Eight copies each of `uInfo32.pas` and `UMethodsFTP.pas`, six copies each of `DBXFPCJSON.pas` and `DBXJsonTools.pas`, two copies of `GifImage.pas`, plus `fMenu.pas` and `View.WebCharts.pas`. Conditional alternatives, compiler-version guards, and conditional attributes expose token sequences the parser cannot handle together. |
| Unsupported Objective-Pascal | 6 | Generated `DBXConnection.pas` copies declare an `objcclass`. |
| Unsupported Delphi class destructor | 1 | The bundled Horse sample declares `class destructor UnInitialize` in `Horse.Core.pas`. Tokyo compiled this form in isolation. |
| Unsupported Delphi identifier characters | 2 | Two MD5 examples use `Encontrou¬`. Delphi 10.2 Tokyo compiled the identifier in isolated Windows-1252 and UTF-8 probes. JCF’s conservative identifier classifier rejects the symbol `¬`. |
| Malformed Pascal source | 3 | `uAtualiza.pas` is missing a Pascal semicolon at line 3864. Tokyo rejected a standalone program containing the two original calls and compiled it once the separator was added. Two identical copies of `uLicenciamentoCashPDV.pas` contain an extra `end;` before the following method. Tokyo rejected that structure in isolation. |
| Intentional safety rejections | 6 | Four files contain embedded NUL bytes. Two files have a UTF-8 BOM followed by invalid UTF-8. |
| **Total** | **50** | |

These are counts for this corpus and profile. Compiler-conditional input is interpreted without branch selection in this run. Enabling JCF’s optional preprocessor changes which tokens reach the parser and needs a known target configuration. The parser also performs syntax recognition without Delphi’s semantic checks.

## Cumulative review against upstream

- Parser additions use the existing lexer, token types, syntax tree, and formatting visitors. Escaped identifiers remove the need for a separate ampersand/name parser path in Pascal code. The standalone ampersand path remains for assembler operands. Bare `inherited` uses the same name lookahead as inherited statements. The changes preserve the existing tokenization of numeric forms such as `&17`, which remain outside JCF’s supported Pascal expressions.
- The layout changes use one original-position capture for continuation indentation and separator alignment. Alignment is limited to supported adjacent sibling declarations or statements with existing column padding. This keeps unrelated expressions outside the alignment pass.
- Preservation settings default to off and the two shipped legacy configurations are byte-for-byte unchanged from the upstream snapshot. Parser acceptance and safer batch writes apply across profiles. Legacy encoding and layout behavior remain available through their original settings.
- Writes stage and replace each destination individually. Backup and source replacement are separate operations, so a successful backup can remain if source replacement later fails. Replacements are not a corpus-wide transaction or a guarantee against concurrent edits. On Unix, directory accessibility is checked before scanning, but the inherited search API handling does not distinguish every enumeration error from the end of a listing.
- All 48 regression tests passed in optimized and runtime-checked Linux builds. Delphi 10.2 Tokyo compiled representative source fixtures, including bare `inherited`, escaped identifiers with a UTF-8 BOM, and escaped assembler operands. The accented Windows-1252 escape fixture elicited the same compiler diagnostic before and after formatting. JCF’s regression tests verify exact Windows-1252 bytes independently. The Windows formatter executable was outside the runtime validation.

To repeat the corpus procedure, copy an unformatted Pascal corpus to a writable disposable tree, run the conservative profile with `-r -inplace`, and capture the log and per-file hashes. Run the same command again on that tree and compare the hashes. Use the same source manifest and profile for comparisons of summary counts. The small checked-in fixtures run without access to the application corpus.
