# Validation report

The historical results below used an earlier conservative profile and a wider corpus with generated and third-party source. The current validation uses the first-party CashPDV manifest and runs on Linux x64, Windows x64, and Delphi 10.2 Tokyo. The corpus scopes differ.

## Compiler-verified Tokyo IFOPT

The [Tokyo compatibility reference](ifopt-tokyo.md) describes the supported syntax. The [complete compiler matrix](tokyo-ifopt-matrix.tsv) records 258 cases per target, including the original 169 supported cases and nine safe rejections. The extension covers whitespace, suffixes, malformed lists, long forms, and inactive directives.

| Delphi 10.2 Tokyo target | Compiled and ran | Compiler rejected | Exact formatter matches | Safe formatter rejections |
| --- | ---: | ---: | ---: | ---: |
| Win32 | 203 | 55 | 192 | 66 |
| Win64 | 203 | 55 | 192 | 66 |

Linux and native Windows matched on all 258 cases per target in optimized and runtime-checked builds. The 66 expected failures returned 7 in all four CLI modes and preserved source, existing backup, and output bytes. Filesystem notifications detected no staging in 528 rejection runs per host.

## Release-blocker verification

The same first-party r8265 manifest was replayed after exclusive staging, numeric-selector lexing, and conditional-state changes. The default profile formatted 1,445 of 1,721 files, left 259 unchanged, and retained the same 17 failures. All 1,721 first-write, check, and second-write output hashes on Linux and native Windows matched the approved manifest. The second write had zero drift. Every successful output passed the conservative reparse and idempotence gates. An independent byte audit found 79 approved casing edits and exact newline, BOM, and inactive-region bytes. Tokyo Debug and Release each recovered the same 16 conditional files. Selecting the ExpressSkins configuration now reports a processing failure at its active include, whose effects cannot be inferred.

The optimized and runtime-checked builds each passed all 83 applicable tests on Linux x64 and all 82 on native Windows x64, out of 85. The suite includes the concurrent staging regression. Separate stress runs checked up to 1,050 files per run against known outputs and original backup or source hashes after all writers exited. The reviewed Linux binary reproduced staging collisions and successful commands with incorrect destination bytes under the same workload. The fixed builds passed that workload.

The original and formatted numeric and conditional fixtures compiled with the Tokyo Win32 compiler. The full Retaguarda Debug and Release builds matched the r8265 BASE diagnostics. The filesystem metadata contract and observed Linux extended attribute and Windows alternate stream behavior are documented in the README.

## Previous first-party CashPDV validation

The r8265 SVN export was checked against a fixed manifest of 1,721 first-party Pascal files. The conservative profile formatted 1,450, left 254 unchanged, and reported 17 parser failures with their input intact. The second pass had zero drift. Linux x64 and Windows x64 agreed on all 1,721 file hashes. The independent byte lexer found 79 canonical casing changes in 32 files. Comments, strings, directives, token lines, encodings, BOMs, and exact newline sequences were preserved.

Explicit Tokyo Win32 Debug and Release profiles recovered 16 files each and retained their inactive spans byte-for-byte. The only remaining failure was the known missing separator in `uAtualiza.pas`. Separate profiles exercised both legacy `VER185` families, the ExpressSkins guards, and the alternate ISAPI header. These are parser and byte checks for the selected branches.

Delphi 10.2 Tokyo built original and formatted `Retaguarda.dproj` for Debug Win32 and Release Win32. Each build emitted the same 1,027 warnings and 184 hints, with matching file, line, code, and message and zero errors. The original and formatted declaration-group fixture also compiled with Tokyo. The native Windows x64 regression run passed all 69 tests. Linux passed all 68 applicable tests in the optimized and runtime-checked builds. The Windows-only test exercises file sharing and replacement.

## Historical scope

The release formatter was tested on Linux with Free Pascal 3.2.2 against a writable, disposable copy of the Retaguarda Pascal corpus. The corpus includes application files, generated sources, third-party code, and duplicate copies. Counts refer to entries seen by the formatter, including skips. The corpus passes used the conservative profile with conditional preprocessing disabled.

The cumulative code review used the tracked Quadroid upstream revision `4d3a7bf`. The escaped-identifier and bare-`inherited` fixes are in `e1c1c8f` and `df6515d`. The latest validation adds three localized grammar changes to that baseline.

## Historical corpus results

| Run | Formatted | Unchanged | Skipped | Failed |
| --- | ---: | ---: | ---: | ---: |
| Fresh batch-safety baseline, before the five parser and preservation stages | 1,654 | 328 | 6 | 222 |
| Fresh baseline at `7dc8213` | 1,724 | 329 | 6 | 151 |
| Fresh copy after escaped identifiers and bare `inherited` | 1,825 | 329 | 6 | 50 |
| Current release, fresh copy | 1,827 | 329 | 6 | 48 |
| Current release, second pass | 0 | 2,156 | 6 | 48 |

Escaped identifiers recovered 99 `tbgwebcharts` files and bare `inherited` recovered the two copies of `UGERPA013.pas`. The RichTextEditor sample’s `frmMain.pas` also regained its original `.&Div` spelling at two call sites. The latest changes recovered `View.WebCharts.pas` through consecutive attribute groups and `Horse.Core.pas` through class destructor support. The latest run produced identical output for every previously successful file.

The audit verified code token bytes and physical line positions, string and directive text, BOM status, and the exact newline sequence for all 1,827 rewritten files. The configured separator after ordinary `//` was the expected comment-text exception. All 48 failed files retained their original bytes. There were no access violations. Second-pass file hashes matched the first-pass output and both runs returned exit code `7` for the remaining conversion errors.

## Separate Tokyo-target run

The eight `uInfo32.pas` copies still stop at a conditional statement with the stock profile. For a separate run, a temporary profile enabled preprocessing with `MSWINDOWS,WIN32,VER320,UNICODE,CONDITIONALEXPRESSIONS` and left `VER185` undefined. The modern branch then reached inline assembler offsets such as `uretici[+4]`, which the unary plus change handles.

All eight copies formatted in both builds and produced identical hashes on their second pass. Each retained its four inactive `VER185` sections byte-for-byte. The token, BOM, and newline audit also passed. This profile was used only for the isolated test. Tokyo compiled the modern branch in a source fixture and rejected the forced `VER185` branch, which exposes an extra `end;`.

## Remaining failures

| Category | Count | Observed cause |
| --- | ---: | --- |
| Unsupported conditional compilation | 31 | Eight copies each of `uInfo32.pas` and `UMethodsFTP.pas`, six copies each of `DBXFPCJSON.pas` and `DBXJsonTools.pas`, two copies of `GifImage.pas`, plus `fMenu.pas`. Conditional alternatives and compiler-version guards expose token sequences the parser cannot handle together. |
| Unsupported Objective-Pascal | 6 | Generated `DBXConnection.pas` copies declare an `objcclass`. |
| Unsupported Delphi identifier characters | 2 | Two MD5 examples use `Encontrou¬` and `encontrou§`. Delphi 10.2 Tokyo compiled both identifiers in isolated Windows-1252 and UTF-8 probes. JCF’s conservative identifier classifier rejects those symbols. |
| Malformed Pascal source | 3 | `uAtualiza.pas` is missing a Pascal semicolon at line 3864. Tokyo rejected a standalone program containing the two original calls and compiled it once the separator was added. Two identical copies of `uLicenciamentoCashPDV.pas` contain an extra `end;` and a stray backtick. Tokyo rejected each construct in isolation. |
| Intentional safety rejections | 6 | Four files contain embedded NUL bytes. Two files have a UTF-8 BOM followed by invalid UTF-8. |
| **Total** | **48** | |

These are counts for this corpus and profile. Compiler-conditional input is interpreted without branch selection in this run. Enabling JCF’s optional preprocessor changes which tokens reach the parser and needs a known target configuration. The parser also performs syntax recognition without Delphi’s semantic checks.

## Cumulative review against upstream

- Parser additions use the existing lexer, token types, syntax tree, and formatting visitors. Escaped identifiers remove the need for a separate ampersand/name parser path in Pascal code. The standalone ampersand path remains for assembler operands. Bare `inherited` uses the same name lookahead as inherited statements. The changes preserve the existing tokenization of numeric forms such as `&17`, which remain outside JCF’s supported Pascal expressions.
- The layout changes use one original-position capture for continuation indentation and separator alignment. Alignment is limited to supported adjacent sibling declarations or statements with existing column padding. This keeps unrelated expressions outside the alignment pass.
- Preservation settings default to off and the two shipped legacy configurations are byte-for-byte unchanged from the upstream snapshot. Parser acceptance and safer batch writes apply across profiles. Legacy encoding and layout behavior remain available through their original settings.
- Writes stage and replace each destination individually. Backup and source replacement are separate operations, so a successful backup can remain if source replacement later fails. Replacements are not a corpus-wide transaction or a guarantee against concurrent edits. On Unix, directory accessibility is checked before scanning, but the inherited search API handling does not distinguish every enumeration error from the end of a listing.
- All 54 regression tests passed in optimized and runtime-checked Linux builds. Delphi 10.2 Tokyo compiled the attribute, class destructor, and inline assembler fixtures before and after formatting. Earlier Tokyo probes validated bare `inherited`, escaped identifiers with a UTF-8 BOM, and escaped assembler operands. The accented Windows-1252 escape fixture elicited the same compiler diagnostic before and after formatting. JCF’s regression tests verify exact Windows-1252 bytes independently. The Windows formatter executable was outside the runtime validation.

To repeat the corpus procedure, copy an unformatted Pascal corpus to a writable disposable tree, run the conservative profile with `-r -inplace`, and capture the log and per-file hashes. Run the same command again on that tree and compare the hashes. Use the same source manifest and profile for comparisons of summary counts. The small checked-in fixtures run without access to the application corpus.
