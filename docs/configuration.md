# Configuration reference

Configuration files use XML settings under `CodeFormatSettings`. Section and setting names in this reference follow the serializer, including historical spellings. Boolean values are written as `True` or `False`. Lists use comma-separated text. The table defaults apply when a setting is absent from a loaded config. The supplied [legacy](../pascal-format.cfg), [alternate](../pascal-format.new.cfg), and [conservative](../pascal-format.conservative.cfg) profiles override some of them.

Pass `-config=<path>` to select a file. Without that flag, the CLI looks for `pascal-format.cfg` alongside the executable.

## Preservation options

| Section | Setting | Default | Conservative profile | Effect |
| --- | --- | --- | --- | --- |
| File | `PreserveFileFormat` | False | True | Uses byte-preserving input and output, retains BOM status, and applies the source line-ending convention. |
| File | `BomlessCodePage` | 0 | 1252 | Selects the encoding for BOM-less identifiers on the preservation path. Values are `0` (unspecified), `1252` (Windows-1252), or `65001` (UTF-8). |
| Indent | `PreserveContinuationIndent` | False | True | Moves continuation lines with their enclosing code and accounts for spacing changes on the anchor line. |
| Returns | `PreserveLineBreaks` | False | True | Preserves statement line breaks, blank lines, and the final newline in clarify mode. |
| Capitalisation | `Canonical` | False | True | Applies case according to parsed token roles. |
| Align | `PreserveAssignmentAlignment` | False | True | Keeps supported assignment columns and formats declaration groups with a consistent separator column when the padding fits. |
| Comments | `PreserveCommentText` | False | True | Keeps empty comments, tabs inside comments, and original newline bytes inside multiline comments. |
| Comments | `SpaceAfterDoubleSlash` | False | False | Adds one separator after ordinary `//` when missing. Existing whitespace, empty comments, documentation markers, decorative separators, and formatter controls are retained. |
| Comments | `SpaceBeforeInlineComment` | False | True | Adds one space when an inline comment touches the preceding code token. Existing spacing and compiler directives are retained. |

In clarify mode, `PreserveLineBreaks` skips wrapping, line joining, and source transforms such as uses sorting, replacements, empty-comment removal, and changes to `begin`/`end` blocks or optional semicolons. `PreserveFileFormat` takes precedence over `ReturnChars`. Both preservation switches are required for mixed line endings. The alignment option takes precedence over `AlignAssign`, `AlignVars`, `AlignFields`, and `AlignConst`. The two comment-spacing switches are explicit exceptions to comment and layout preservation.

A declaration group is a run of adjacent sibling record or class fields, variables, constants, or parameter declarations. The formatter measures separator positions after ordinary spacing. It uses a common column if the separator sits within `MaxColumn` columns of the declaration start and the largest added gap is no more than `MaxVariance` (defaults 60 and 10). Wider groups use ordinary spacing throughout. Blank lines, standalone comments, directives, and grammar boundaries divide groups. Multiline constant initializers can continue across lines within a group. Parameters with different hanging starts use ordinary spacing. Consecutive assignments retain their supported existing columns.

The conservative profile enables `Capitalisation.Canonical` and disables `SpecificWordCaps`, `Identifiers`, `NotIdent`, `UnitNameCaps`, and `PreProcessor`. Canonical capitalization applies lowercase to keywords, word operators, and grammatical directives, and uses exact spelling for built-ins such as `String`, `AnsiString`, `WideString`, `UnicodeString`, `True`, `False`, and `nil`. Ordinary identifier spellings, escaped names, and compiler-directive text are preserved by this pass. Cast-like calls and other ambiguous references retain their spelling. Set `Canonical=False` to use the legacy casing categories when `Capitalisation.Enabled=True`, or disable `Capitalisation` to keep existing case. The profile sets `AddBlockEndSemicolon`, `SortUsesInterface`, and `SortUsesImplmentation` to `False`. These transforms are already bypassed with line-break preservation enabled.

## Layout options

### Indent

| Default | Settings |
| --- | --- |
| True | `IndentLibraryProcs`, `KeepCommentsWithCodeInGlobals`, `KeepCommentsWithCodeInProcs`, `KeepCommentsWithCodeInClassDef`, `KeepCommentsWithCodeElsewhere`, `IndentCaseElse`, `IndentCaseLabels`, `IndentInterfaceGuid`, `IndentMethodParams` |
| False | `HasFirstLevelIndent`, `IndentBeginEnd`, `IndentProcedureBody`, `IndentElse`, `IndentNestedTypes`, `IndentVarAndConstInClass` |
| 2 | `IndentationSpaces`, `FirstLevelIndent` |
| 1 | `IndentbeginEndSpaces` |

`HasFirstLevelIndent` and `IndentBeginEnd` enable their respective width settings. For continuation indentation preservation, see the first table.

### Spaces

| Default | Settings |
| --- | --- |
| True | `TabsToSpaces`, `FixSpacing` |
| False | `SpacesToTabs`, `SpaceBeforeClassHeritage`, `UseMaxSpacesInCode`, `SpaceBeforeOpenBracketsInFunctionDeclaration`, `SpaceBeforeOpenBracketsInFunctionCall`, `SpaceBeforeOpenSquareBracketsInExpression`, `SpaceAfterOpenBrackets`, `SpaceBeforeCloseBrackets`, `MoveSpaceToBeforeColon` |
| 2 | `SpacesPerTab`, `SpacesForTab`, `MaxSpacesInCode` |
| 0 | `SpacesBeforeColonVar`, `SpacesBeforeColonConst`, `SpacesBeforeColonParam`, `SpacesBeforeColonFn`, `SpacesBeforeColonClassVar`, `SpacesBeforeColonRecordField`, `SpacesBeforeColonCaseLabel`, `SpacesBeforeColonLabel`, `SpacesBeforeColonInGeneric` |
| 0 (always) | `SpaceForOperator` |

`SpacesPerTab` controls expansion. `SpacesForTab` controls conversion back to tabs. The operator style uses the three-state values below.

### Returns

The three-state styles used in this section are `0` (always), `1` (leave), and `2` (never).

| Default | Settings |
| --- | --- |
| True | `RemoveBadReturns`, `AddGoodReturns`, `RemoveVarReturns`, `NoReturnsInProperty`, `RemoveReturns` (blank lines around blocks), `RemoveProcHeaderBlankLines`, `RemoveConsecutiveBlankLines` |
| False | `UsesOnePerLine`, `BreakAfterUses`, `RemoveExpressionReturns`, `RemoveProcedureDefReturns`, `RemoveVarBlankLines` |
| 90 | `MaxLineLength` |
| 4 | `MaxConsecutiveBlankLines` |
| 1 | `NumReturnsAfterFinalEnd`, `MaxBlankLinesInSection`, `LinesBeforeProcedure` |
| 0 (always) | `BeforeCompilerDirectStatements`, `AfterCompilerDirectStatements` |
| 1 (leave) | `Block`, `BlockBegin`, `Label`, `LabelBegin`, `CaseLabel`, `CaseBegin`, `CaseElse`, `CaseElseBegin`, `EndElse`, `BeforeCompilerDirectUses`, `BeforeCompilerDirectGeneral`, `AfterCompilerDirectUses`, `AfterCompilerDirectGeneral` |
| 2 (never) | `ElseIf`, `ElseBegin` |
| 1 (only if a suitable break exists) | `WhenRebreakLines`. Other values are `0` (off) and `2` (usually). |
| 0 (leave as-is) | `ReturnChars`. Other values are `1` (LF), `2` (CRLF), and `3` (platform default). |

### Align, comments, and assembler

| Section | Default | Settings |
| --- | --- | --- |
| Align | False | `AlignAssign`, `AlignConst`, `AlignTypedef`, `AlignVars`, `AlignComment`, `AlignFields`, `InterfaceOnly` |
| Align | 2 | `MinColumn` |
| Align | 60 | `MaxColumn` |
| Align | 10 | `MaxVariance`, `MaxVarianceInterface` |
| Align | 0 | `MaxUnalignedStatements` |
| Comments | True | `RemoveEmptyDoubleSlashComments`, `RemoveEmptyCurlyBraceComments` |
| Asm | 3 (leave alone) | `Caps` |
| Asm | True | `BreaksAfterLabelEnabled`, `StatementIndentEnabled`, `ParamsIndentEnabled` |
| Asm | 2 | `BreaksAfterLabel` |
| Asm | 7 | `StatementIndent` |
| Asm | 15 | `ParamsIndent` |

## Case and conditional preprocessing

Case numbers are `0` (upper), `1` (lower), `2` (mixed), and `3` (leave alone). Escaped identifier tokens retain their spelling, including the ampersand.

| Section | Setting | Default |
| --- | --- | --- |
| Capitalisation | `Enabled` | True |
| Capitalisation | `Canonical` | False |
| Capitalisation | `ReservedWords`, `Operators`, `Directives`, `Constants`, `Types` | 1 (lower) |
| SpecificWordCaps, Identifiers, NotIdent, UnitNameCaps | `Enabled` | True in each section |
| SpecificWordCaps, Identifiers, NotIdent, UnitNameCaps | `Words` | Empty in each section |
| PreProcessor | `Enabled` | True if omitted from a loaded config. The shipped profiles explicitly disable it. |
| PreProcessor | `DefinedSymbols` | `MSWINDOWS,WIN32,DELPHI5_UP` if omitted |
| PreProcessor | `DefinedOptions` | Empty |

The case lists specify desired spellings for matching words. The preprocessor symbol and option lists apply only to JCF’s optional directive evaluator. Supply the actual symbols and option states for your target, for example `MSWINDOWS,WIN32,VER320,UNICODE,CONDITIONALEXPRESSIONS,DEBUG` and `R+,Q-`. The corresponding project can define `RELEASE` in place of `DEBUG`.

When enabled, the evaluator handles brace and parenthesis-star directives, nested conditions, `IFDEF`, `IFNDEF`, `IFOPT`, and `IF`/`ELSEIF` with Boolean literals, `Defined`, parentheses, and `not`, `and`, `or`, and `xor`. Active `DEFINE`, `UNDEF`, and compiler switches update the state for later directives in the same file. Switch examples include `{$R-}`, `{$RANGECHECKS OFF}`, and `{$R-,Q+}`. In Delphi, combined short switches use commas without intervening spaces. `IFOPT` needs exactly one known state for a short switch. The formatter fails processing if a conditional depends on a state that an unsupported option form may have changed. [Delphi compiler directives](https://docwiki.embarcadero.com/RADStudio/Athens/en/Delphi_compiler_directives)

Inactive spans are carried through as exact bytes after lexing. Active include files, compiler option stacks, numeric compiler-version expressions, and `Declared` cause processing to fail before writing when the evaluator encounters them. The evaluator uses the supplied project symbols and settings plus directives in the current file. It cannot infer compiler defaults or arbitrary effects of other compilation inputs. For signed option tests, explicitly identify a Tokyo Windows target with `VER320` and `WIN32` or `WIN64`. The [Tokyo IFOPT compatibility reference](ifopt-tokyo.md) lists measured switch transitions, including the non-Boolean results for `A`, `Y`, and `Z`.

With preprocessing disabled, the conservative parser sees the combined source and preserves complete conditional regions byte-for-byte. It can still reject mutually exclusive branches when their combined grammar is invalid. The legacy profiles keep their unselected formatting behavior.

## Diagnostics, source transforms, and obfuscation

| Section | Setting | Default |
| --- | --- | --- |
| Clarify | `OnceOffs` | 0 (off). `1` requests the historical once-off pass after formatting. `2` selects it alone. No once-off operations are currently registered. |
| Clarify | `Warnings`, `WarnUnusedParams` | True |
| Clarify | `IgnoreUnusedParams` | `Sender` when the list is empty and unused-parameter warnings are enabled |
| Clarify | `FileExtensions` | `pas,pp,dpr` when the list is empty |
| Transform | `BeginEndStyle` | 1 (leave). `0` adds blocks where supported. `2` removes eligible blocks. |
| Transform | `AddBlockEndSemicolon`, `SortUsesInterface`, `SortUsesImplmentation`, `SortUsesBreakOnReturn`, `SortUsesBreakOnComment`, `SortUsesNoComments` | True |
| Transform | `SortUsesProgram` | False |
| Transform | `SortUsesSortOrder` | 0 (alphabetical). Other values are `1` (reverse alphabetical), `2` (short to long), and `3` (long to short). |
| Replace | `Enabled` | False |
| Replace | `Words` | Empty |
| Uses | `RemoveEnabled`, `InsertInterfaceEnabled`, `InsertImplementationEnabled`, `FindReplaceEnabled` | False |
| Uses | `Remove`, `InsertInterface`, `InsertImplementation`, `Find`, `Replace` | Empty |
| Obfuscate | `Enabled` | False. The CLI selects the mode using `-obfuscate` or `-clarify`. |
| Obfuscate | `Caps` | 1 (lower) |
| Obfuscate | `RemoveComments`, `RemoveWhiteSpace`, `RemoveIndent`, `RebreakLines` | True |

Obfuscation is a separate mode with its own whitespace and case settings. Use clarify mode for conservative formatting.
