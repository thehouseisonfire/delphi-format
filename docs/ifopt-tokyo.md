# Delphi 10.2 Tokyo IFOPT compatibility

The explicit preprocessor supports `IFOPT` with Delphi 10.2 Tokyo Windows targets. Set `DefinedSymbols` to the actual build symbols, including `VER320` and exactly one of `WIN32` and `WIN64`. Configure actual initial switch settings in `DefinedOptions`, or set a switch in active source before querying it. Project and IDE defaults vary. The formatter starts with an unknown value for any switch whose initial setting is missing or conflicted. An unsupported entry in `DefinedOptions` prevents `IFOPT` evaluation in that run.

The table records the results of compiling and running generated Pascal programs with `dcc32` and `dcc64`. The programs checked both signs after each setting and emitted different runtime markers for the two branches of each query. Both compilers produced the same switch results. The [full compatibility matrix](tokyo-ifopt-matrix.tsv) lists the probe outcomes. Their target-symbol markers differed as expected.

## Signed options and long-form names

For the switches below, using the short positive setting makes its positive query true and its negative query false. The short negative setting does the reverse. The listed long forms with `ON` and `OFF` have the same results as the short positive and negative settings. The default column shows an unconfigured command-line probe. It is an observation for the tested compiler invocation.

| Switch | Supported long form | Observed default query that was true |
| --- | --- | --- |
| `B` | `BOOLEVAL` | `B-` |
| `C` | `ASSERTIONS` | `C+` |
| `D` | `DEBUGINFO` | `D+` |
| `E` | Short form | `E-` |
| `F` | Short form | `F-` |
| `G` | `IMPORTEDDATA` | `G+` |
| `H` | `LONGSTRINGS` | `H+` |
| `I` | `IOCHECKS` | `I+` |
| `J` | Short form | `J-` |
| `K` | Short form | `K-` |
| `L` | `LOCALSYMBOLS` | `L+` |
| `M` | `TYPEINFO` | `M-` |
| `N` | Short form | `N+` |
| `O` | `OPTIMIZATION` | `O+` |
| `P` | `OPENSTRINGS` | `P+` |
| `Q` | `OVERFLOWCHECKS` | `Q-` |
| `R` | `RANGECHECKS` | `R-` |
| `S` | `STACKCHECKS` | `S-` |
| `T` | `TYPEDADDRESS` | `T-` |
| `U` | `SAFEDIVIDE` | `U-` |
| `V` | `VARSTRINGCHECKS` | `V+` |
| `W` | `STACKFRAMES` | `W-` |
| `X` | `EXTENDEDSYNTAX` | `X+` |

## Alignment, reference information, and enum size

These three switches have known states in which both signs test false. A configured setting uses the compiler's switch spelling. For example, initial `Y+` represents the state in which both queries are false.

| Setting in active source | Positive query | Negative query |
| --- | --- | --- |
| `A-`, `A1`, `ALIGN OFF`, `ALIGN 1` | False | True |
| `A+`, `A2`, `A4`, `A8`, `A16`, `ALIGN ON`, `ALIGN 2/4/8/16` | False | False |
| `Y-`, `REFERENCEINFO OFF`, `DEFINITIONINFO OFF` | False | True |
| `Y+`, `REFERENCEINFO ON` | False | False |
| `YD`, `DEFINITIONINFO ON` | True | False |
| `Z-`, `Z1`, `MINENUMSIZE 1` | True | False |
| `Z+`, `Z2`, `Z4`, `MINENUMSIZE 2/4` | False | False |

The default command-line probes observed both alignment queries false, the positive reference query true, and the positive enum size query true. Changing `D` or `DEBUGINFO`, or `L` or `LOCALSYMBOLS`, kept the already established `Y` query result in the tested sequences. Conversely, the reference and definition directives left the `D` and `L` query results intact.

Short switches in one directive are read in order, with commas and without intervening space. In the tested compiler, `YD` and `A16` apply their settings and end switch-list evaluation. For example, after `{$Q-}{$D+,YD,Q+}`, the `Q-` query remains true. A long form applies one setting. A comma after the long form begins annotation.

## Directive syntax and safe failures

The directive name or short switch starts immediately after `$` in both brace and parenthesis-star directives. Tokyo rejects a space, tab, or line break there, including inside inactive code. Spaces and tabs can separate a long-form name or `IFOPT` from its argument on the same line. An immediately adjacent comma continues a short switch list. Whitespace before the comma begins annotation, while whitespace after a continuing comma makes the list invalid. `YD` ends the list only when followed by a token boundary. For example, Tokyo rejects `YD1` and `YDannotation`.

Queries support a short letter followed by `+` or `-` and optional whitespace-separated annotation. The formatter rejects numeric and long-form queries such as `{$IFOPT Z1}`, `{$IFOPT YD}`, and `{$IFOPT RANGECHECKS OFF}`. Some compiler-accepted forms are outside explicit selection, including adjacent query suffixes and unmodeled long-form arguments such as `ALIGN 016` and `RANGECHECKS ON+`. Unmodeled directives that could affect compiler options clear the known states. A supported active setting can subsequently establish the state for its switch.

An unsupported compiler target, unresolved initial option, malformed option directive or switch list, active include, or option stack stops explicit selection when the evaluator cannot select a branch reliably. The evaluator checks directive headers and supported `IFOPT` spelling even in inactive code. Inactive switch arguments never update option state and inactive source is carried through byte-for-byte. When preprocessing is disabled, the conservative profile preserves complete conditional regions byte-for-byte. Processing failures precede file staging and replacement.

## Reproduce the compiler and formatter comparison

On Windows run `python tests/tokyo_ifopt_matrix.py compile <dcc32-or-dcc64> <new-build-directory>` and save its JSON output. The runner compiles the probes and launches their console executables for branch markers. On Linux or Windows run `python tests/tokyo_ifopt_matrix.py verify <matrix.json> <formatter> pascal-format.conservative.cfg <new-work-directory> --target WIN32` with `WIN32` or `WIN64` matching the compiler used. The verifier calculates the expected active edits from those markers, compares exact bytes, checks idempotence, and tests all four CLI modes for each expected failure.
