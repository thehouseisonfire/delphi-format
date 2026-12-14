unit PreProcessorParseTree;

{(*}
(*------------------------------------------------------------------------------
 Delphi Code formatter source code 

The Original Code is PreProcessorParseTree, released October 2003.
The Initial Developer of the Original Code is Anthony Steele. 
Portions created by Anthony Steele are Copyright (C) 1999-2008 Anthony Steele.
All Rights Reserved. 
Contributor(s): Anthony Steele. 

The contents of this file are subject to the Mozilla Public License Version 1.1
(the "License"). you may not use this file except in compliance with the License.
You may obtain a copy of the License at http://www.mozilla.org/NPL/

Software distributed under the License is distributed on an "AS IS" basis,
WITHOUT WARRANTY OF ANY KIND, either express or implied.
See the License for the specific language governing rights and limitations 
under the License.

Alternatively, the contents of this file may be used under the terms of
the GNU General Public License Version 2 or later (the "GPL") 
See http://www.gnu.org/licenses/gpl.html
------------------------------------------------------------------------------*)
{*)}
{$I JcfGlobal.inc}

interface

{ AFS 16 Oct 2003
  parse tree for preprocessor symbols
}

uses
  { delphi }
  Classes,
  { local }
  Tokens, SourceTokenList, SourceToken;

type
  TIfOptResult = (iorUnknown, iorNeither, iorPositive, iorNegative);
  TIfOptStates = array['A'..'Z'] of TIfOptResult;

  TPreProcessorParseTree = class(TObject)
  private
    { stage of the token list }
    fcTokens: TSourceTokenList;
    fiCurrentTokenIndex: integer;

    { state from the preprocessor statements }
    fbPreprocessorIncluded: boolean;
    fcDefinedSymbols: TStringList;
    FIfOptStates: TIfOptStates;
    FTokyoIfOpt: Boolean;
    FUnknownInitialSetting: Boolean;

    procedure ParseProcessorBlock;

    procedure CheckSymbol(const Symbol: string);
    procedure LoadInitialOptions(const Options: TStrings);
    procedure ApplyCompilerDirective(const Text: string);
    function OptionIsDefined(const Option: string): Boolean;
    procedure ParseDefine(const psSymbol: string);
    procedure ParseUndef(const psSymbol: string);
    procedure ParseIfDef(const psSymbol: string);
    procedure ParseIfNotDef(const psSymbol: string);
    procedure ParseIfOpt(const Text: string);
    procedure ParseIfExpr(const psExpr: string);
    procedure ParseElseIf(const psExpr: string; var pbAlreadyMatchedClause: boolean);
    procedure ParseElse(const pbAlreadyMatchedClause: boolean);

    procedure ParseNonPreProc(const peEndTokens: TPreProcessorSymbolTypeSet);
    procedure ParseOptTail(pbAlreadyMatchedClause: boolean);
{$hints off}
    procedure ParsePreProcessorDirective(const peSymbolType: TPreProcessorSymbolType);
      overload;
{$hints on}
    procedure ParsePreProcessorDirective(
      const peSymbolTypes: TPreProcessorSymbolTypeSet); overload;

    procedure RemoveDefinedSymbol(const psSymbol: string);
    function SymbolIsDefined(const psSymbol: string): boolean;


    function CurrentToken: TSourceToken;

    procedure CompactTokens;

    procedure NextToken;
  public
    constructor Create;
    destructor Destroy; override;

    procedure ProcessTokenList(const pcTokens: TSourceTokenList);
    function EvalPreProcessorExpression(const psExpression: string): boolean;
    procedure AddDefinedSymbol(const psSymbol: string);
  end;

procedure SelectConditionalBranches(const pcTokens: TSourceTokenList);

implementation

uses
  { delphi }
  SysUtils, //Forms,
  { local }
  PreProcessorExpressionTokenise, PreProcessorExpressionParser,
  ParseError, JcfSettings, JcfStringUtils;

procedure SelectConditionalBranches(const pcTokens: TSourceTokenList);
var
  lcParser: TPreProcessorParseTree;
begin
  lcParser := TPreProcessorParseTree.Create;
  try
    lcParser.ProcessTokenList(pcTokens);
  finally
    lcParser.Free;
  end;
end;


{ right, we need a grammar

  unit -> non-preproc [preproc non-preproc]...

  preproc ->
    Define
    Undef
    Ifdef
    Ifndef
    Ifopt
    If

  Define ->
    '$DEFINE' symbol

  undef ->
    '$UNDEF' symbol

  ifdef ->
    '$IFDEF' symbol non-preproc opt-tail '$ENDIF'

  ifndef ->
    '$IFNDEF' symbol non-preproc opt-tail '$ENDIF'

  ifopt ->
    '$IFOFT' compileroption non-preproc opt-tail '$ENDIF'

  if ->
    '$IF' expr non-preproc opt-tail '$IFEND'

  opt-tail -> opt-elseif opt-else

  opt-elseif ->
    ['$ELSEIF' expr non-preproc]...
  opt-else ->
    ['$ELSE' non-preproc]

  non-preproc -> 0 or more statements that are not preproc
  symbol -> an identifier
  expr ->

  Build a tree, or try to exclude those not worthy?
  This will set the PreprocessedOut flag on tokens

}


constructor TPreProcessorParseTree.Create;
begin
  inherited;

  fiCurrentTokenIndex := 0;

  fcDefinedSymbols := TStringList.Create;
  fcDefinedSymbols.Sorted := True;
  fcDefinedSymbols.Duplicates := dupIgnore;

  // import user settings 
  fcDefinedSymbols.Assign(FormatSettings.PreProcessor.DefinedSymbols);
  // Use the supplied compiler identity, not symbols introduced by this source.
  FTokyoIfOpt := SymbolIsDefined('VER320') and not SymbolIsDefined('FPC') and
    (SymbolIsDefined('WIN32') xor SymbolIsDefined('WIN64'));
  LoadInitialOptions(FormatSettings.PreProcessor.DefinedOptions);
end;

destructor TPreProcessorParseTree.Destroy;
begin
  FreeAndNil(fcDefinedSymbols);

  inherited;
end;


procedure TPreProcessorParseTree.NextToken;
begin
  Inc(fiCurrentTokenIndex);
end;

function TPreProcessorParseTree.CurrentToken: TSourceToken;
begin
  if fcTokens = nil then
    Result := nil
  else if fiCurrentTokenIndex >= fcTokens.Count then
    Result := nil
  else
    Result := fcTokens.SourceTokens[fiCurrentTokenIndex];
end;

function IsDirectiveWordChar(const Ch: Char): Boolean;
begin
  Result := Ch in ['A'..'Z', 'a'..'z', '0'..'9', '_'];
end;

function IsDirectiveSpace(const Ch: Char): Boolean;
begin
  Result := Ch in [' ', #9];
end;

function DirectiveText(const Token: TSourceToken): string;
var
  Raw: string;
begin
  Raw := Token.SourceCode;
  if Raw[1] = '{' then
    Result := Copy(Raw, 3, Length(Raw) - 3)
  else
    Result := Copy(Raw, 4, Length(Raw) - 5);
  // PreProcessorText has already been trimmed for classification.
  if (Result = '') or not (Result[1] in ['A'..'Z', 'a'..'z']) then
    raise TEParseError.Create('Invalid compiler directive spelling', Token);
end;

procedure TPreProcessorParseTree.ProcessTokenList(const pcTokens: TSourceTokenList);
var
  liLoop:  integer;
  lcToken: TSourceToken;
begin
  Assert(pcTokens <> nil);

  fcTokens := pcTokens;

  for liLoop := 0 to fcTokens.Count - 1 do
  begin
    lcToken := fcTokens.SourceTokens[liLoop];

    if lcToken.CommentStyle = eCompilerDirective then
    begin
      // Tokyo checks directive headers even inside inactive conditions.
      DirectiveText(lcToken);
      lcToken.GeneratePreProcessorData;
    end;
  end;


  {   unit -> non-preproc [preproc non-preproc]... }
  fiCurrentTokenIndex    := 0;
  fbPreprocessorIncluded := True;

  while fiCurrentTokenIndex < pcTokens.Count do
  begin
    lcToken := pcTokens.SourceTokens[fiCurrentTokenIndex];
    lcToken.PreProcessedOut := False;

    if lcToken.CommentStyle = eCompilerDirective then
      ParseProcessorBlock
    else
      NextToken;
  end;

  CompactTokens;
end;

procedure TPreProcessorParseTree.ParseProcessorBlock;
var
  lcToken: TSourceToken;
begin
  {  preproc ->
    Define
    Undef
    Ifdef
    Ifndef
    Ifopt
    If
 }
  lcToken := CurrentToken;
  Assert(lcToken <> nil);

  case lcToken.PreprocessorSymbol of
  ppDefine:
    ParseDefine(lcToken.PreProcessorText);
  ppUndef:
    ParseUndef(lcToken.PreProcessorText);
  ppIfDef:
    ParseIfDef(lcToken.PreProcessorText);
  ppIfNotDef:
    ParseIfNotDef(lcToken.PreProcessorText);
  ppIfOpt:
    ParseIfOpt(DirectiveText(lcToken));
  ppIfExpr:
    ParseIfExpr(lcToken.PreProcessorText);
  ppNone:
    begin
      if fbPreprocessorIncluded then
        ApplyCompilerDirective(DirectiveText(lcToken));
      NextToken;
    end;
  else
    raise TEParseError.Create('Unexpected preprocessor symbol', lcToken);
  end;
end;


function IsSignedOption(const Option: string): Boolean;
begin
  Result := (Length(Option) >= 2) and (Option[1] in ['A'..'Z']) and (Option[2] in ['+', '-']);
end;

// Result means "recognised spelling". Length is also returned for unsupported
// numeric forms so a compiler option cannot silently retain a stale state.
function ReadShortOption(const Text: string; Start: Integer;
  out OptionLength: Integer; out State: TIfOptResult): Boolean;
var
  Option: string;
  Letter: Char;
begin
  Result := False;
  OptionLength := 0;
  State := iorUnknown;
  if Start >= Length(Text) then
    Exit;
  Letter := Text[Start];
  if not (Letter in ['A'..'Z']) then
    Exit;
  if Text[Start + 1] in ['+', '-'] then
    OptionLength := 2
  else if (Letter = 'Y') and (Text[Start + 1] = 'D') then
    OptionLength := 2
  else if (Letter in ['A', 'Z']) and CharIsDigit(Text[Start + 1]) then
  begin
    OptionLength := 2;
    while (Start + OptionLength <= Length(Text)) and CharIsDigit(Text[Start + OptionLength]) do
      Inc(OptionLength);
  end
  else
    Exit;

  Option := Copy(Text, Start, OptionLength);
  // These are the observed IFOPT query results in Tokyo, not a translation
  // from the spelling of a switch into its apparent Boolean value.
  case Letter of
    'A':
      if (Option = 'A-') or (Option = 'A1') then
        State := iorNegative
      else if (Option = 'A+') or (Option = 'A2') or (Option = 'A4') or
        (Option = 'A8') or (Option = 'A16') then
        State := iorNeither;
    'Y':
      case Option[2] of
        '-': State := iorNegative;
        '+': State := iorNeither;
        'D': State := iorPositive;
      end;
    'Z':
      if (Option = 'Z-') or (Option = 'Z1') then
        State := iorPositive
      else if (Option = 'Z+') or (Option = 'Z2') or (Option = 'Z4') then
        State := iorNeither;
  else
    if Option[2] = '+' then
      State := iorPositive
    else
      State := iorNegative;
  end;
  Result := True;
end;

procedure TPreProcessorParseTree.LoadInitialOptions(const Options: TStrings);
var
  I, OptionLength: Integer;
  Option: string;
  State: TIfOptResult;
  Seen: array['A'..'Z'] of Boolean;
begin
  FillChar(Seen, SizeOf(Seen), 0);
  for I := 0 to Options.Count - 1 do
  begin
    Option := UpperCase(Trim(Options[I]));
    if not ReadShortOption(Option, 1, OptionLength, State) or
      (OptionLength <> Length(Option)) or (State = iorUnknown) then
      FUnknownInitialSetting := True
    else if Seen[Option[1]] then
    begin
      if FIfOptStates[Option[1]] <> State then
        FIfOptStates[Option[1]] := iorUnknown;
    end
    else
    begin
      Seen[Option[1]] := True;
      FIfOptStates[Option[1]] := State;
    end;
  end;
end;

procedure TPreProcessorParseTree.ApplyCompilerDirective(const Text: string);
const
  ShortNames = 'ABCDGHILMOPQRSTUVWXYZY';
  LongNames: array[1..Length(ShortNames)] of string = (
    'ALIGN', 'BOOLEVAL', 'ASSERTIONS', 'DEBUGINFO', 'IMPORTEDDATA',
    'LONGSTRINGS', 'IOCHECKS', 'LOCALSYMBOLS', 'TYPEINFO', 'OPTIMIZATION',
    'OPENSTRINGS', 'OVERFLOWCHECKS', 'RANGECHECKS', 'STACKCHECKS',
    'TYPEDADDRESS', 'SAFEDIVIDE', 'VARSTRINGCHECKS', 'STACKFRAMES',
    'EXTENDEDSYNTAX', 'REFERENCEINFO', 'MINENUMSIZE', 'DEFINITIONINFO');
var
  Index, Start, OptionLength: Integer;
  Name, Argument, Setting, UpperText: string;
  Letter: Char;
  State: TIfOptResult;
begin
  UpperText := UpperCase(Text);
  Index := 1;
  if ReadShortOption(UpperText, Index, OptionLength, State) then
  begin
    repeat
      Setting := Copy(UpperText, Index, OptionLength);
      Inc(Index, OptionLength);
      if (State = iorUnknown) or ((Setting = 'YD') and (Index <= Length(Text)) and
        IsDirectiveWordChar(Text[Index])) then
        raise TEParseError.Create('Unsupported compiler switch "' + Text + '"', CurrentToken);

      FIfOptStates[Setting[1]] := State;
      // Tokyo stops reading the list after a valid YD or A16.
      if (Setting = 'YD') or (Setting = 'A16') then
        Exit;
      if (Index > Length(Text)) or (Text[Index] <> ',') then
        Exit;
      Inc(Index);
    until not ReadShortOption(UpperText, Index, OptionLength, State);
    raise TEParseError.Create('Unsupported compiler switch list "' + Text + '"', CurrentToken);
  end;

  while (Index <= Length(Text)) and IsDirectiveWordChar(Text[Index]) do
    Inc(Index);
  Name := Copy(UpperText, 1, Index - 1);
  if (Name = 'I') or (Name = 'INCLUDE') then
    raise TEParseError.Create('Cannot select conditional branches across an active include',
      CurrentToken);
  if (Name = 'PUSHOPT') or (Name = 'POPOPT') or (Name = 'PUSH') or (Name = 'POP') then
    raise TEParseError.Create('Cannot select conditional branches with compiler option stacks',
      CurrentToken);

  Start := Index;
  while (Index <= Length(Text)) and IsDirectiveSpace(Text[Index]) do
    Inc(Index);
  // Long switch names and their arguments must be on the same line.
  Argument := '';
  if Index > Start then
  begin
    Start := Index;
    while (Index <= Length(Text)) and not CharIsWhiteSpace(Text[Index]) and (Text[Index] <> ',') do
      Inc(Index);
    Argument := Copy(UpperText, Start, Index - Start);
  end;
  for Index := Low(LongNames) to High(LongNames) do
    if Name = LongNames[Index] then
    begin
      Letter := ShortNames[Index];
      Setting := '';
      if (Letter in ['A', 'Z']) and (Argument <> '') and CharIsDigit(Argument[1]) then
        Setting := Letter + Argument
      else if (Letter <> 'Z') and (Argument = 'OFF') then
        Setting := Letter + '-'
      else if (Letter <> 'Z') and (Argument = 'ON') then
        if Name = 'DEFINITIONINFO' then
          Setting := 'YD'
        else
          Setting := Letter + '+';

      if not ReadShortOption(Setting, 1, OptionLength, State) or
        (OptionLength <> Length(Setting)) or (State = iorUnknown) then
        raise TEParseError.Create('Unsupported compiler switch "' + Text + '"', CurrentToken);
      FIfOptStates[Letter] := State;
      Exit;
    end;

  // $R and $L with a filename are resource and object-file directives.
  if (Name = 'R') or (Name = 'L') then
  begin
    if (Argument = '') or (Argument[1] in ['+', '-']) then
      raise TEParseError.Create('Unsupported compiler directive "' + Text + '"', CurrentToken);
    Exit;
  end;
  if (Length(Name) = 1) or ((Length(Name) > 1) and CharIsDigit(Name[2])) then
    raise TEParseError.Create('Unsupported compiler switch "' + Text + '"', CurrentToken);
  // These directives do not modify any IFOPT state. An unmodeled directive
  // can be an alias for a switch, including when its argument has a suffix.
  if (Name <> 'APPTYPE') and (Name <> 'CODEPAGE') and (Name <> 'ENDREGION') and
    (Name <> 'LINK') and (Name <> 'MESSAGE') and (Name <> 'REGION') and
    (Name <> 'RESOURCE') and (Name <> 'WARN') then
    FillChar(FIfOptStates, SizeOf(FIfOptStates), Ord(iorUnknown));
end;

function TPreProcessorParseTree.OptionIsDefined(const Option: string): Boolean;
var
  State: TIfOptResult;
begin
  if not FTokyoIfOpt then
    raise TEParseError.Create('IFOPT branch selection requires a Delphi 10.2 Tokyo Windows target',
      CurrentToken);
  if FUnknownInitialSetting then
    raise TEParseError.Create('Unsupported initial compiler option in DefinedOptions', CurrentToken);
  State := FIfOptStates[Option[1]];
  if State = iorUnknown then
    raise TEParseError.Create('Set exactly one compiler option state for "' +
      Option[1] + '" in DefinedOptions or in source', CurrentToken);
  Result := ((Option[2] = '+') and (State = iorPositive)) or
    ((Option[2] = '-') and (State = iorNegative));
end;

procedure TPreProcessorParseTree.CheckSymbol(const Symbol: string);
var
  I: Integer;
begin
  if (Symbol = '') or not (CharIsAlpha(Symbol[1]) or (Symbol[1] = '_')) then
    raise TEParseError.Create('Expected a conditional compilation symbol', CurrentToken);
  for I := 2 to Length(Symbol) do
    if not (CharIsAlphaNum(Symbol[I]) or (Symbol[I] = '_')) then
      raise TEParseError.Create('Invalid conditional compilation symbol "' +
        Symbol + '"', CurrentToken);
end;

procedure TPreProcessorParseTree.ParseDefine(const psSymbol: string);
begin
  if fbPreprocessorIncluded then
  begin
    CheckSymbol(psSymbol);
    AddDefinedSymbol(psSymbol);
  end;
  NextToken;
end;

procedure TPreProcessorParseTree.ParseUndef(const psSymbol: string);
begin
  if fbPreprocessorIncluded then
  begin
    CheckSymbol(psSymbol);
    RemoveDefinedSymbol(psSymbol);
  end;
  NextToken;
end;


procedure TPreProcessorParseTree.ParseIfDef(const psSymbol: string);
var
  lbEval, lbWasIncluded: boolean;
begin
  {  ifdef ->
    '$IFDEF' symbol non-preproc opt-tail '$ENDIF' }
  lbWasIncluded := fbPreprocessorIncluded;

  if fbPreprocessorIncluded then
  begin
    CheckSymbol(psSymbol);
    lbEval := SymbolIsDefined(psSymbol);
  end
  else
    lbEval := False;

  fbPreprocessorIncluded := lbEval;
  NextToken;

  ParseNonPreProc(PREPROC_BLOCK_END);
  { must not include the else block if
   - the expr was true & the first block was in
   - the whole thing is inside a larger block that's out }
  ParseOptTail(lbEval or ( not lbWasIncluded));
  ParsePreProcessorDirective([ppEndIf, ppIfEnd]);

  fbPreprocessorIncluded := lbWasIncluded;
end;

procedure TPreProcessorParseTree.ParseIfExpr(const psExpr: string);
var
  lbEval, lbWasIncluded: boolean;
begin
  lbWasIncluded := fbPreprocessorIncluded;

  if fbPreprocessorIncluded then
    lbEval := EvalPreProcessorExpression(psExpr)
  else
    lbEval := False;

  fbPreprocessorIncluded := lbEval;
  NextToken;

  ParseNonPreProc(PREPROC_BLOCK_END);
  { must not include the else block if
   - the expr was true & the first block was in
   - the whole thing is inside a larger block that's out }
  ParseOptTail(lbEval or ( not lbWasIncluded));
  ParsePreProcessorDirective([ppEndIf, ppIfEnd]);
  fbPreprocessorIncluded := lbWasIncluded;

end;

procedure TPreProcessorParseTree.ParseIfNotDef(const psSymbol: string);
var
  lbEval, lbWasIncluded: boolean;
begin
  lbWasIncluded := fbPreprocessorIncluded;

  if fbPreprocessorIncluded then
  begin
    CheckSymbol(psSymbol);
    lbEval := not SymbolIsDefined(psSymbol);
  end
  else
    lbEval := False;

  fbPreprocessorIncluded := lbEval;
  NextToken;

  ParseNonPreProc(PREPROC_BLOCK_END);
  { must not include the else block if
   - the expr was true & the first block was in
   - the whole thing is inside a larger block that's out }
  ParseOptTail(lbEval or ( not lbWasIncluded));
  ParsePreProcessorDirective([ppEndIf, ppIfEnd]);

  fbPreprocessorIncluded := lbWasIncluded;
end;

procedure TPreProcessorParseTree.ParseIfOpt(const Text: string);
var
  lbEval, lbWasIncluded: boolean;
  Index: Integer;
  Option: string;
begin
  Index := Length('IFOPT') + 1;
  if (Index > Length(Text)) or not IsDirectiveSpace(Text[Index]) then
    raise TEParseError.Create('Invalid or unsupported IFOPT option "' + Text + '"', CurrentToken);
  while (Index <= Length(Text)) and IsDirectiveSpace(Text[Index]) do
    Inc(Index);
  Option := UpperCase(Copy(Text, Index, MaxInt));
  if not IsSignedOption(Option) or
    ((Length(Option) > 2) and not CharIsWhiteSpace(Option[3])) then
    raise TEParseError.Create('Invalid or unsupported IFOPT option "' + Option + '"', CurrentToken);

  lbWasIncluded := fbPreprocessorIncluded;
  if fbPreprocessorIncluded then
    lbEval := OptionIsDefined(Option)
  else
    lbEval := False;

  fbPreprocessorIncluded := lbEval;
  NextToken;

  ParseNonPreProc(PREPROC_BLOCK_END);
  { must not include the else block if
   - the expr was true & the first block was in
   - the whole thing is inside a larger block that's out }
  ParseOptTail(lbEval or ( not lbWasIncluded));
  ParsePreProcessorDirective([ppEndIf, ppIfEnd]);
  fbPreprocessorIncluded := lbWasIncluded;
end;

procedure TPreProcessorParseTree.ParsePreProcessorDirective(
  const peSymbolType: TPreProcessorSymbolType);
begin
  ParsePreProcessorDirective([peSymbolType]);
end;

procedure TPreProcessorParseTree.ParsePreProcessorDirective(
  const peSymbolTypes: TPreProcessorSymbolTypeSet);
var
  lcToken: TSourceToken;
begin
  lcToken := CurrentToken;
  if lcToken = nil then
    raise TEParseError.Create('Missing conditional compilation terminator at end of file. Expected ' +
      PreProcSymbolTypeSetToString(peSymbolTypes), nil);

  if lcToken.CommentStyle <> eCompilerDirective then
    raise TEParseError.Create('Expected compiler directive', lcToken);

  if not (lcToken.PreprocessorSymbol in peSymbolTypes) then
    raise TEParseError.Create('Expected compiler directive ' +
      PreProcSymbolTypeSetToString(peSymbolTypes), lcToken);

  NextToken;
end;


procedure TPreProcessorParseTree.ParseNonPreProc(
  const peEndTokens: TPreProcessorSymbolTypeSet);
var
  lcToken: TSourceToken;
begin
  { go forward until another preprocessor tag is found. or end of file }
  while (fiCurrentTokenIndex < fcTokens.Count) do
  begin
    lcToken := CurrentToken;
    Assert(lcToken <> nil);

    lcToken.PreProcessedOut := not fbPreprocessorIncluded;

    if (lcToken.CommentStyle = eCompilerDirective) then
    begin
      if lcToken.PreprocessorSymbol in peEndTokens then
      begin
        lcToken.PreProcessedOut := False;
        break;
      end;

      // if we are preproc'd in then parse these
      ParseProcessorBlock;
    end
    else
      NextToken;
  end;
end;

procedure TPreProcessorParseTree.ParseOptTail(pbAlreadyMatchedClause: boolean);
var
  lcToken: TSourceToken;
begin
  lcToken := CurrentToken;

  while (lcToken <> nil) and (lcToken.PreprocessorSymbol = ppElseIf) do
  begin
    ParseElseIf(lcToken.PreProcessorText, pbAlreadyMatchedClause);
    lcToken := CurrentToken;
  end;

  if (lcToken <> nil) and (lcToken.PreprocessorSymbol = ppElse) then
    ParseElse(pbAlreadyMatchedClause);
end;

procedure TPreProcessorParseTree.ParseElse(const pbAlreadyMatchedClause: boolean);
begin
  NextToken;

  fbPreprocessorIncluded := ( not pbAlreadyMatchedClause);
  ParseNonPreProc([ppEndIf, ppIfEnd]);
end;

procedure TPreProcessorParseTree.ParseElseIf(const psExpr: string;
  var pbAlreadyMatchedClause: boolean);
begin
  if not pbAlreadyMatchedClause then
  begin
    { if we have't already passed an if/elseif condition, then try this one
      if we have already passed one, then it doesn't matter if this one is true
      we're not going to go there. }
    fbPreprocessorIncluded := EvalPreProcessorExpression(psExpr);
    pbAlreadyMatchedClause := fbPreprocessorIncluded;
  end
  else
    fbPreprocessorIncluded := False;

  NextToken;

  ParseNonPreProc([ppElse, ppElseIf, ppEndIf, ppIfEnd]);
end;

procedure TPreProcessorParseTree.AddDefinedSymbol(const psSymbol: string);
begin
  if (psSymbol <> '') and ( not SymbolIsDefined(psSymbol)) then
    fcDefinedSymbols.Add(psSymbol);
end;

procedure TPreProcessorParseTree.RemoveDefinedSymbol(const psSymbol: string);
var
  liIndex: integer;
begin
  liIndex := fcDefinedSymbols.IndexOf(psSymbol);
  if liIndex >= 0 then
    fcDefinedSymbols.Delete(liIndex);
end;

function TPreProcessorParseTree.SymbolIsDefined(const psSymbol: string): boolean;
begin
  Result := fcDefinedSymbols.IndexOf(psSymbol) >= 0;
end;

function TPreProcessorParseTree.EvalPreProcessorExpression(
  const psExpression: string): boolean;
var
  lcTokeniser: TPreProcessorExpressionTokeniser;
  lcParser:    TPreProcessorExpressionParser;
begin
  if psExpression = '' then
    raise TEParseError.Create('Missing conditional compilation expression', CurrentToken);
  lcTokeniser := TPreProcessorExpressionTokeniser.Create;
  lcParser    := TPreProcessorExpressionParser.Create;
  try
    // tokenise
    try
      lcTokeniser.Expression := psExpression;
      lcTokeniser.Tokenise;
    except
      on E: Exception do
        raise TEParseError.Create('Exception tokenising "' + psExpression +
          '": ' + E.Message, CurrentToken);
    end;

    if lcTokeniser.HasError then
      raise TEParseError.Create('Unsupported conditional compilation expression "' +
        psExpression + '"', CurrentToken);
    try
      lcParser.Tokens := lcTokeniser.Tokens;
      lcParser.DefinedSymbols := fcDefinedSymbols;
      Result := lcParser.Parse;
    except
      on E: Exception do
        raise TEParseError.Create('Exception parsing "' + psExpression +
          '": ' + E.Message, CurrentToken);
    end;
  finally
    lcTokeniser.Free;
    lcParser.Free;
  end;
end;


{ hide the bits that are preprocessed out }
procedure TPreProcessorParseTree.CompactTokens;
var
  liLoop:    integer;
  lsOutText, lsFileName: string;
  lcCurrentToken, lcExcludedText: TSourceToken;
begin

  // right, what's out?
  liLoop := 0;
  while liLoop < fcTokens.Count - 1 do
  begin
    lcCurrentToken := fcTokens.SourceTokens[liLoop];

    if lcCurrentToken.PreprocessedOut then
    begin
      lsOutText := '';
      lsFileName := lcCurrentToken.FileName;

      while (lcCurrentToken <> nil) and lcCurrentToken.PreprocessedOut do
      begin
        lsOutText := lsOutText + lcCurrentToken.SourceCode;
        fcTokens.Delete(liLoop);
        lcCurrentToken.Free; // not an owning list, must manually avoid leak 

        { next one will have shifted up }
        lcCurrentToken := fcTokens.SourceTokens[liLoop];
      end;

      lcExcludedText := TSourceToken.Create;
      lcExcludedText.FileName := lsFileName;
      lcExcludedText.TokenType := ttConditionalCompilationRemoved;
      lcExcludedText.SourceCode := lsOutText;

      fcTokens.Insert(liLoop, lcExcludedText);
    end
    else
      Inc(liLoop);
  end;
end;

end.
