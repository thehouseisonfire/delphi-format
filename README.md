# Pascal Code Formatter

A JEDI Code Formatter (JCF) command-line fork for Delphi and Free Pascal. It builds on Quadroid’s formatter and Bee Jay’s JCF CLI, which originated in the Lazarus port of Anthony Steele’s JCF. See the upstream projects and [license](LICENSE.md). [Quadroid JCF](https://github.com/quadroid/jcf-pascal-format) · [Bee Jay’s CLI](https://github.com/git-bee/jcf-cli)

## Distribuição para a equipe

Consulte o [guia em português](docs/distribuicao.md) para instalar, atualizar e usar os pacotes Windows x64 e Linux x64, incluindo a integração com Delphi 10.2 Tokyo e o fluxo de locks do SVN. A [preparação da release](docs/release.md) registra a validação, a tag e o workflow.

## Conservative formatting

The conservative profile focuses on changes that are easy to review in an existing codebase. It corrects indentation and spacing while keeping line breaks, identifier spelling, and source bytes that carry meaning. It can retain intentional multiline indentation and simple column alignment without reflowing statements. It leaves uses order, block delimiters, and optional semicolons alone. It inserts a missing separator after ordinary `//` comments and a missing space before inline comments.

The existing [legacy profile](pascal-format.cfg) and [upstream alternate profile](pascal-format.new.cfg) retain their settings. Select the [conservative profile](pascal-format.conservative.cfg) explicitly. See the [configuration reference](docs/configuration.md) for XML options, defaults, and precedence.

```sh
# Preview a single file and leave its input untouched
./pascal-format -config=pascal-format.conservative.cfg -out Preview.pas MyUnit.pas

# Format a directory tree, keeping a backup of each changed file
./pascal-format -config=pascal-format.conservative.cfg -r -backup path/to/sources
```

## Encoding and line endings

The conservative profile writes the original encoding and BOM status. It handles a UTF-8 BOM explicitly and interprets BOM-less identifiers as Windows-1252 by default under this profile. Use `File.BomlessCodePage=65001` for known BOM-less UTF-8 sources. An unconditional supported `{$CODEPAGE ...}` directive can select UTF-8 or Windows-1252 before non-ASCII code is read. A BOM takes precedence. JCF does no encoding detection on unmarked files.

With `PreserveFileFormat` and `PreserveLineBreaks` enabled in clarify mode, JCF retains the exact sequence of CRLF, LF, and bare CR, even inside multiline comments. CRLF counts as one line ending. LF followed by CR counts as two. The presence or absence of a final newline is preserved. If formatting changes the sequence, JCF fails before replacing the source.

The preservation path rejects UTF-16 and UTF-32 BOMs, embedded NUL bytes, and malformed UTF-8 in input identified as UTF-8. It also rejects unsupported or conflicting code-page declarations when interpreting BOM-less source. With `PreserveFileFormat` enabled in modes that can change the line layout, input must use a single LF or CRLF convention. Legacy file I/O with `PreserveFileFormat=False` uses upstream encoding behavior, which can add a UTF-8 BOM to BOM-less input.

## Batch processing and failures

| Flag | Behavior |
| --- | --- |
| `-f` | Process a single file. This is the default input mode. |
| `-d` | Process eligible files in one directory. |
| `-r` | Process eligible files recursively. |
| `-out` | Write a separate output file, normally `Unit.fmt.pas` beside `Unit.pas`. For a single file, pass the destination immediately after `-out` and the source separately. |
| `-backup` | Replace changed files and save their original bytes as `Unit.bak.pas`. An earlier backup at that path can be replaced. |
| `-inplace` | Replace changed files without a backup. This is the default output mode. |

Batch scanning skips unlisted extensions, hidden or system entries, symbolic links or reparse points encountered during scanning, special files, and files with a `.bak` or `.fmt` suffix before the source extension. The default batch extensions are `pas`, `pp`, and `dpr`. A profile can override them with `Clarify.FileExtensions`.

The CLI reports file failures and continues processing subsequent files. It stages output beside its destination and replaces the destination only after writing the staged file. Parsing or writing failures leave the affected source intact. Unchanged source files are left untouched in in-place and backup modes. Replacements happen per file, so successful writes remain in place if a later file fails.

The summary reports formatted, unchanged, skipped, and failed entries. Detected directory errors are reported separately. The CLI returns `0` for success and `7` for conversion or directory failures. Config and invocation errors can return other nonzero codes. Run `pascal-format -?` for the command-line reference.

## Known limitations

JCF parses complete Pascal source files before it formats them. It can reject valid compiler or dialect syntax. Formatting controls such as `//jcf:format=off` and `//jcf:format=on` govern formatting passes and still require the input to parse.

The Delphi grammar handles stacked attribute groups, including compiler directives between groups, and qualified class destructor implementations. The Win32 inline assembler parser accepts both unary signs in operands, including offsets such as `Values[+4]`.

Conditional preprocessing is off in the conservative profile. The parser sees both sides of a conditional and may fail when alternatives cannot be parsed together, such as mutually exclusive method bodies. The inherited optional preprocessor evaluates a subset of directives using its own symbols and options. It does not reproduce the compiler’s build environment. Keep it off for general batch use and use an explicit profile for a known target when preprocessing is necessary.

The [validation report](docs/validation.md) records the final 2,210-entry corpus run, classifies the remaining failures, and describes a separate test of the eight `uInfo32.pas` copies with Tokyo-target preprocessing.

## Build, install, and test

The verified Linux build uses Free Pascal 3.2.2 for x86-64 with the FCL and Free Vision units, Bash, and the vendored Lazarus utilities. The regression suite uses Python 3 and the standard library.

```sh
bash build.sh
./pascal-format '-?'
python3 -B -m unittest discover -s tests -v
```

The release build uses a fresh unit directory to avoid stale FPC units. For a runtime-checked debug build, run the following from the repository root.

```sh
debug_dir=$(mktemp -d)
(
  cd App
  fpc pascal_format.dpr -Px86_64 -Mobjfpc -Sachi -O- -g -gl -gw3 \
    -Cr -Co -Ci -Ct -B -Fi../Include -Fu../lazutils \
    -FU"$debug_dir" -FE"$debug_dir" -opascal-format-debug
)
JCF_EXECUTABLE="$debug_dir/pascal-format-debug" python3 -B -m unittest discover -s tests -v
```

For a user-local Linux install, place the executable on your `PATH` and pass the installed config explicitly.

```sh
install -d "$HOME/.local/bin" "$HOME/.config/pascal-format"
install -m 755 pascal-format "$HOME/.local/bin/pascal-format"
install -m 644 pascal-format.cfg pascal-format.conservative.cfg "$HOME/.config/pascal-format/"
pascal-format -config="$HOME/.config/pascal-format/pascal-format.conservative.cfg" -out MyUnit.pas
```

For the plain `pascal-format` invocation, the default configuration is `pascal-format.cfg` alongside the executable. The Windows x64 release build uses Free Pascal 3.2.2 with the Win64 target installed. Run `powershell -File distribution/build-windows.ps1` with `fpc.exe` on PATH, or supply the compiler path through `-Compiler`. Point editor integrations at that executable and profile. The corpus validation was run on Linux. Delphi 10.2 Tokyo was used to check representative source syntax.

## Editor integration

Pass the executable path, `-config=<path>`, and the current file to an editor task. Use `-backup` while evaluating the formatter on a project. Quadroid’s upstream extension and demo show a VS Code integration. [VS Code extension](https://github.com/quadroid/vscode-pascal-formatter) · [Demo](pascal_format_vscode.gif)
