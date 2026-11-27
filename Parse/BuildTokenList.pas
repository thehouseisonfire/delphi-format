{(*}
(*------------------------------------------------------------------------------
 Delphi Code formatter source code

The Original Code is BuildTokenList.pas, released April 2000.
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

unit BuildTokenList;

{ AFS 29 Nov 1999
 converts the input string of chars into a list of tokens
 This is the lexical analysis phase of the parsing

 2014.11.02 ~bk Added lexing of binary constants (ex. -> const a=%101001;)
}

{$I JcfGlobal.inc}

interface

uses
  { local }
  Tokens, SourceToken, SourceTokenList;

type

  TBuildTokenList = class(TObject)
  private
    { property implementation }
    fsSourceCode: String;
    fsFileName: string;
    fiSourceCodePage, fiEffectiveCodePage, fiDeclaredCodePage: Integer;
    fiConditionalDepth: Integer;
    fbReadCodePageDirective, fbConditionalCodePage, fbNonAsciiCode: Boolean;
    fbPreserveLineBreaks: Boolean;

    { woker procs }
    fiCurrentIndex: integer;

    procedure SetSourceCode(const Value: String);

    function Current: Char;
    function CurrentChars(const piCount: integer): String;
    function ForwardChar(const piOffset: integer): Char;
    function ForwardChars(const piOffset, piCount: integer): String;
    procedure Consume(const piCount: integer = 1);
    function EndOfFile: boolean;
    function EndOfFileAfter(const piChars: integer): boolean;

    { implementation of GetNextToken }
    function TryReturn(const pcToken: TSourceToken): boolean;

    function TryCurlyComment(const pcToken: TSourceToken): boolean;
    function TrySlashComment(const pcToken: TSourceToken): boolean;
    function TryBracketStarComment(const pcToken: TSourceToken): boolean;

    function TryWhiteSpace(const pcToken: TSourceToken): boolean;
    function TryLiteralString(const pcToken: TSourceToken;
      const pcDelimiter: Char): boolean;

    function TryNumber(const pcToken: TSourceToken): boolean;
    function TryHexNumber(const pcToken: TSourceToken): boolean;
    function TryBinNumber(const pcToken: TSourceToken): boolean; // ~bk 14.11.01

    function TryDots(const pcToken: TSourceToken): boolean;

    function TryAssign(const pcToken: TSourceToken): boolean;

    function TrySingleCharToken(const pcToken: TSourceToken): boolean;

    function TryPunctuation(const pcToken: TSourceToken): boolean;
    function TryWord(const pcToken: TSourceToken): boolean;
    function IdentifierCharWidth(const piOffset: Integer; const pbAllowDigit: Boolean): Integer;
    procedure ReadEncodingDirective(const pcToken: TSourceToken);

    function GetNextToken: TSourceToken;

  protected

  public
    constructor Create;
    destructor Destroy; override;

    function BuildTokenList: TSourceTokenList;

    property SourceCode: String read fsSourceCode write SetSourceCode;
    property FileName: string read fsFileName write fsFileName;
    property SourceCodePage: Integer read fiSourceCodePage write fiSourceCodePage;
    property ReadCodePageDirective: Boolean read fbReadCodePageDirective write fbReadCodePageDirective;
    property EffectiveCodePage: Integer read fiEffectiveCodePage;
    property PreserveLineBreaks: Boolean read fbPreserveLineBreaks write fbPreserveLineBreaks;
  end;


implementation

uses
  SysUtils, Character,
  { local }
  JcfStringUtils, JcfSystemUtils;

function CheckMultiByte(const pcChar: char): boolean;
begin
  Result := False;
  {if GetRegSettings.CheckMultiByteChars then
    Result := IsMultiByte(pcChar);}
end;

{ TBuildTokenList }

constructor TBuildTokenList.Create;
begin
  inherited;
  SourceCode := '';
end;

destructor TBuildTokenList.Destroy;
begin
  inherited;
end;

procedure TBuildTokenList.SetSourceCode(const Value: String);
begin
  fsSourceCode := Value;
  // reset the index
  fiCurrentIndex := 1;
end;

function TBuildTokenList.GetNextToken: TSourceToken;
var
  lcNewToken: TSourceToken;
  liWidth: Integer;
  liCodePoint: Cardinal;

  procedure DoAllTheTries;
  begin
    { first look for return }
    if TryReturn(lcNewToken) then
      exit;
    { comments }
    if TryCurlyComment(lcNewToken) then
      exit;
    if TrySlashComment(lcNewToken) then
      exit;
    if TryBracketStarComment(lcNewToken) then
      exit;
    { the rest }
    if TryWhiteSpace(lcNewToken) then
      exit;
    if TryLiteralString(lcNewToken, NativeSingleQuote) then
      exit;
    if TryLiteralString(lcNewToken, NativeDoubleQuote) then
      exit;

    if TryWord(lcNewToken) then
      exit;
    if (Ord(Current) >= $80) and
      (fbReadCodePageDirective or (fiEffectiveCodePage <> 0)) then
    begin
      lcNewToken.TokenType := ttUnknown;
      if fiEffectiveCodePage = Utf8CodePage then
        liWidth := Utf8CodePoint(fsSourceCode, fiCurrentIndex, liCodePoint)
      else
        liWidth := 1;
      if liWidth = 0 then
        liWidth := 1;
      lcNewToken.SourceCode := CurrentChars(liWidth);
      Consume(liWidth);
      Exit;
    end;
    if TryNumber(lcNewToken) then
      exit;
    if TryHexNumber(lcNewToken) then
      exit;
    if TryBinNumber(lcNewToken) then // ~bk 2014.11.01
      exit;

    if TryDots(lcNewToken) then
      exit;

    { attempt assign before colon }
    if TryAssign(lcNewToken) then
      exit;

    if TryPunctuation(lcNewToken) then
      exit;

    if TrySingleCharToken(lcNewToken) then
      exit;

    { default }
    lcNewToken.TokenType  := ttUnknown;
    lcNewToken.SourceCode := Current;
    Consume(1);
  end;

begin
  if EndOfFile then
    Result := nil
  else
  begin
    lcNewToken := TSourceToken.Create;
    try
      lcNewToken.FileName := FileName;
      DoAllTheTries;

      lcNewToken.WordType := WordTypeOfToken(lcNewToken.TokenType);
      Result := lcNewToken;
    except
      lcNewToken.Free;
      raise;
    end;
  end;
end;

{-------------------------------------------------------------------------------
  worker fns for GetNextComment }

function TBuildTokenList.TryBracketStarComment(const pcToken: TSourceToken): boolean;
var
  liCommentLength: integer;

  procedure MoveToCommentEnd;
  begin
    { comment is ended by *) or by EOF (bad source) }
    while True do
    begin
      if EndOfFileAfter(liCommentLength) then
        break;

      if CheckMultiByte(ForwardChar(liCommentLength)) then
      begin
        liCommentLength := liCommentLength + 2;
        continue;
      end;

      if ForwardChars(liCommentLength, 2) = '*)' then
        break;

      inc(liCommentLength);
    end;

    // include the comment end
    if EndOfFileAfter(liCommentLength) then
      raise Exception.Create('Unterminated parenthesis-star comment');
    Inc(liCommentLength, 2);
  end;


begin
  Result := False;
  if not (Current = '(') then
    exit;


  if CurrentChars(2) <> '(*' then
    exit;

  { if the comment starts with (*) that is not the end of the comment }
  liCommentLength := 2;

  MoveToCommentEnd;

  pcToken.TokenType := ttComment;
  pcToken.CommentStyle := eBracketStar;
  pcToken.SourceCode := CurrentChars(liCommentLength);
  Consume(liCommentLength);

  Result := True;
end;

function TBuildTokenList.TryCurlyComment(const pcToken: TSourceToken): boolean;
var
  liCommentLength: integer;
  procedure MoveToCommentEnd;
  var
    lForwardChar: char;
  begin
    // In Delphi, an opening brace inside a brace comment is literal text.
    while True do
    begin
      if EndOfFileAfter(liCommentLength) then
        raise Exception.Create('Unterminated brace comment');
      lForwardChar:=ForwardChar(liCommentLength);
      if CheckMultiByte(lForwardChar) then
      begin
        liCommentLength := liCommentLength + 2;
        continue;
      end;
      Inc(liCommentLength);
      if lForwardChar = '}' then
        break;
    end;
  end;

begin
  Result := False;
  if Current <> '{' then
    exit;

  pcToken.TokenType  := ttComment;
  liCommentLength := 1;

  { compiler directive are the comments with a $ just after the open-curly
    this is always the case }
  if ForwardChar(1) = '$' then
    pcToken.CommentStyle := eCompilerDirective
  else
    pcToken.CommentStyle := eCurlyBrace;

  MoveToCommentEnd;

  pcToken.SourceCode := CurrentChars(liCommentLength);
  Consume(liCommentLength);

  Result := True;
end;

function TBuildTokenList.TrySlashComment(const pcToken: TSourceToken): boolean;
var
  liCommentLength: integer;

  procedure MoveToCommentEnd;
  begin
    { comment is ended by return or by EOF (bad source) }
    while True do
    begin
      if EndOfFileAfter(liCommentLength) then
        break;

      if CheckMultiByte(ForwardChar(liCommentLength)) then
      begin
        liCommentLength := liCommentLength + 2;
        continue;
      end;

      if CharIsReturn(ForwardChar(liCommentLength)) then
        break;

      inc(liCommentLength);
    end;
  end;

begin
  Result := False;
  if Current <> '/' then
    exit;

  { until end of line or file }
  if CurrentChars(2) <> '//' then
    exit;

  liCommentLength := 2;

  MoveToCommentEnd;

  pcToken.TokenType := ttComment;
  pcToken.CommentStyle := eDoubleSlash;
  pcToken.SourceCode := CurrentChars(liCommentLength);
  Consume(liCommentLength);

  Result := True;
end;


function TBuildTokenList.TryReturn(const pcToken: TSourceToken): boolean;
var
  chNext: Char;
  Width: Integer;
begin
  Result := False;
  if not CharIsReturn(Current) then
    exit;

  Result := True;
  pcToken.TokenType  := ttReturn;
  if fbPreserveLineBreaks then
  begin
    Width := SourceLineBreakWidth(fsSourceCode, fiCurrentIndex);
    pcToken.SourceCode := CurrentChars(Width);
    Consume(Width);
    Exit;
  end;

  pcToken.SourceCode := Current;
  Consume;
  if fiCurrentIndex > Length(fsSourceCode) then
    exit;

  { concat the next return char if it is not the same
    This will recognise <cr><lf> or <lf><cr>, but not <cr><cr> }
  chNext := Current;
  if CharIsReturn(chNext) and (chNext <> pcToken.SourceCode[1]) then
  begin
    pcToken.SourceCode := pcToken.SourceCode + chNext;
    Consume;
  end;
end;

{ complexities like 'Hello'#32'World' and #$12'Foo' are assemlbed in the parser }
function TBuildTokenList.TryLiteralString(const pcToken: TSourceToken;
  const pcDelimiter: Char): boolean;
begin
  Result := False;

  if Current = pcDelimiter then
  begin
    Result := True;
    { read the opening ' }
    pcToken.SourceCode := pcToken.SourceCode + Current;
    Consume;

    { read until the close ' }
    repeat
      if (Current = #0) or CharIsReturn(Current) then
        raise Exception.Create('Unterminated string: ' + pcToken.SourceCode);

      { two quotes in a row are still part of the string }
      if (Current = pcDelimiter) then
      begin
        { two consecutive quote chars inside string, read them }
        if (ForwardChar(1) = pcDelimiter) then
        begin
          pcToken.SourceCode := pcToken.SourceCode + CurrentChars(2);
          Consume(2);
        end
        else
        begin
          { single quote char ends string }
          pcToken.SourceCode := pcToken.SourceCode + Current;
          Consume;
          break;
        end;
      end
      else
      begin
        { normal char, read it }
        pcToken.SourceCode := pcToken.SourceCode + Current;
        Consume;
      end;

    until False;

    pcToken.TokenType := ttQuotedLiteralString;
  end;
end;


function TBuildTokenList.IdentifierCharWidth(const piOffset: Integer; const pbAllowDigit: Boolean): Integer;
var
  CodePoint, Supplementary: Cardinal;
  Index, Width: Integer;
  Ch: Char;
  Encoding: UnicodeString;
  Category: TUnicodeCategory;
begin
  Result := 0;
  Index := fiCurrentIndex + piOffset;
  if Index > Length(fsSourceCode) then
    Exit;
  Ch := fsSourceCode[Index];
  CodePoint := Ord(Ch);
  if CodePoint < $80 then
  begin
    if CharIsWordChar(Ch) or (pbAllowDigit and CharIsDigit(Ch)) then
      Result := 1;
    Exit;
  end;

  fbNonAsciiCode := True;
  case fiEffectiveCodePage of
    Windows1252CodePage:
      begin
        Width := 1;
        // In this range Windows-1252 differs from Latin-1. Only these
        // entries are letters; the others are punctuation, symbols or undefined.
        case CodePoint of
          $8A: CodePoint := $0160;
          $8C: CodePoint := $0152;
          $8E: CodePoint := $017D;
          $9A: CodePoint := $0161;
          $9C: CodePoint := $0153;
          $9E: CodePoint := $017E;
          $9F: CodePoint := $0178;
          $80..$89, $8B, $8D, $8F..$99, $9B, $9D: Exit;
        end;
      end;
    Utf8CodePage:
      begin
        Width := Utf8CodePoint(fsSourceCode, Index, CodePoint);
        if Width = 0 then
          Exit;
      end;
  else
    Exit;
  end;

  if CodePoint <= $FFFF then
    Category := TCharacter.GetUnicodeCategory(WideChar(CodePoint))
  else
  begin
    Supplementary := CodePoint - $10000;
    SetLength(Encoding, 2);
    Encoding[1] := WideChar($D800 + (Supplementary shr 10));
    Encoding[2] := WideChar($DC00 + (Supplementary and $3FF));
    Category := TCharacter.GetUnicodeCategory(Encoding, 1);
  end;
  if (Category in [TUnicodeCategory.ucUppercaseLetter, TUnicodeCategory.ucLowercaseLetter,
    TUnicodeCategory.ucTitlecaseLetter, TUnicodeCategory.ucModifierLetter,
    TUnicodeCategory.ucOtherLetter]) or
    (pbAllowDigit and (Category in [TUnicodeCategory.ucDecimalNumber,
      TUnicodeCategory.ucNonSpacingMark, TUnicodeCategory.ucCombiningMark,
      TUnicodeCategory.ucEnclosingMark])) then
    Result := Width;
end;

function TBuildTokenList.TryWord(const pcToken: TSourceToken): boolean;
var
  Start, Width: Integer;
  Escaped: Boolean;
begin
  Escaped := Current = '&';
  Width := IdentifierCharWidth(Ord(Escaped), False);
  Result := Width > 0;
  if not Result then
    Exit;

  Start := fiCurrentIndex;
  if Escaped then
    Consume;
  repeat
    Consume(Width);
    Width := IdentifierCharWidth(0, True);
  until Width = 0;
  pcToken.SourceCode := Copy(fsSourceCode, Start, fiCurrentIndex - Start);

  pcToken.TokenType := ttIdentifier;
  if not Escaped then
  begin
    pcToken.TokenType := TypeOfToken(pcToken.SourceCode);
    if pcToken.TokenType = ttUnknown then
      pcToken.TokenType := ttIdentifier;
  end;
end;

procedure TBuildTokenList.ReadEncodingDirective(const pcToken: TSourceToken);
var
  Text, Name, Value: string;
  I, CodePage: Integer;
begin
  if pcToken.CommentStyle = eCompilerDirective then
    Text := Copy(pcToken.SourceCode, 3, Length(pcToken.SourceCode) - 3)
  else if (pcToken.CommentStyle = eBracketStar) and
    (Copy(pcToken.SourceCode, 1, 3) = '(*$') then
    Text := Copy(pcToken.SourceCode, 4, Length(pcToken.SourceCode) - 5)
  else
    Exit;

  I := 1;
  while (I <= Length(Text)) and (CharIsWordChar(Text[I]) or CharIsDigit(Text[I])) do
    Inc(I);
  Name := UpperCase(Copy(Text, 1, I - 1));

  if (Name = 'IF') or (Name = 'IFDEF') or (Name = 'IFNDEF') or (Name = 'IFOPT') then
    Inc(fiConditionalDepth)
  else if (Name = 'ENDIF') or (Name = 'IFEND') then
  begin
    if fiConditionalDepth > 0 then
      Dec(fiConditionalDepth);
  end;

  if Name <> 'CODEPAGE' then
    Exit;
  Value := UpperCase(StrTrimQuotes(Trim(Copy(Text, I, MaxInt))));
  if (Value = 'UTF8') or (Value = 'UTF-8') or (Value = '65001') then
    CodePage := Utf8CodePage
  else if (Value = '1252') or (Value = 'CP1252') or (Value = 'WINDOWS-1252') then
    CodePage := Windows1252CodePage
  else
    CodePage := 0;

  if fiConditionalDepth > 0 then
  begin
    // Without evaluating symbols, a conditional declaration cannot select
    // an encoding for non-ASCII code.
    if CodePage <> fiEffectiveCodePage then
      fbConditionalCodePage := True;
    Exit;
  end;
  if CodePage = 0 then
    raise Exception.Create('Unsupported source code page: ' + Value);
  if ((fiDeclaredCodePage <> 0) and (fiDeclaredCodePage <> CodePage)) or
    (fbNonAsciiCode and (fiEffectiveCodePage <> CodePage)) then
    raise Exception.Create('Conflicting or late source code page declaration');
  fiDeclaredCodePage := CodePage;
  fiEffectiveCodePage := CodePage;
end;

function TBuildTokenList.TryWhiteSpace(const pcToken: TSourceToken): boolean;
begin
  Result := False;
  if not CharIsWhiteSpaceNoReturn(Current) then
    exit;

  pcToken.TokenType  := ttWhiteSpace;
  pcToken.SourceCode := Current;
  Consume;

  { concat any subsequent return chars }
  while CharIsWhiteSpaceNoReturn(Current) do
  begin
    pcToken.SourceCode := pcToken.SourceCode + Current;
    Consume;
  end;

  Result := True;
end;

function TBuildTokenList.TryAssign(const pcToken: TSourceToken): boolean;
var
  TwoChars: String;
begin
  Result := False;

  if not (CharInSet(Char(Current), [':', '+', '-', '*', '/'])) then
    exit;

  TwoChars := CurrentChars(2);

  if TwoChars = ':=' then
    pcToken.TokenType := ttAssign
  else
  if TwoChars = '+=' then
    pcToken.TokenType := ttPlusAssign
  else
  if TwoChars = '-=' then
    pcToken.TokenType := ttMinusAssign
  else
  if TwoChars = '*=' then
    pcToken.TokenType := ttTimesAssign
  else
  if TwoChars = '/=' then
    pcToken.TokenType := ttFloatDivAssign
  else
    exit;

  pcToken.SourceCode := TwoChars;
  Consume(2);

  Result := True;
end;

function TBuildTokenList.TryNumber(const pcToken: TSourceToken): boolean;
var
  lbHasDecimalSep: boolean;
begin
  Result := False;

  { recognise a number -
   they don't start with a '.' but may contain one

   a minus sign in front is considered unary operator not part of the number
   this is bourne out by the compiler considering
    '- 0.3' and -0.3' to be the same value
    and -.3 is not legal at all }

  { first one must be a digit }
  if not CharIsDigit(Current) then
    exit;

  if (Current = '.') or (Current = '-') then
    exit;

  pcToken.TokenType  := ttNumber;
  pcToken.SourceCode := Current;
  Consume;
  lbHasDecimalSep := False;

  { concat any subsequent number chars
    only one decimal seperator allowed

    also NB that two dots can be array range, as in
    var foo = array[1..100] of integer;
    ie one dat = decimal
    two dots = end of number
  }
  while CharIsDigit(Current) or (Current = '.') do
  begin
    // have we got to the dot?
    if (Current = '.') then
    begin
      if CurrentChars(2) = '..' then
        break;

      if lbHasDecimalSep then
        // oops! a second one
        break
      else
        lbHasDecimalSep := True;
    end;

    pcToken.SourceCode := pcToken.SourceCode + Current;
    Consume;
  end;

  { scientific notation suffix, eg 3e2 = 30, 2.1e-3 = 0.0021 }

  { check for a trailing 'e' }
  if CharInSet(Current, ['e', 'E']) then
  begin
    // sci notation mode
    pcToken.SourceCode := pcToken.SourceCode + Current;
    Consume;

    // can be a minus or plus here
    if CharInSet(Current, ['-', '+']) then
    begin
      pcToken.SourceCode := pcToken.SourceCode + Current;
      Consume;
    end;

    { exponent must be integer }
    while CharIsDigit(Current) do
    begin
      pcToken.SourceCode := pcToken.SourceCode + Current;
      Consume;
    end;
  end;

  Result := True;
end;

{ NB: do not localise '.' with DecimalSeperator
  Delphi source code does *not* change for this }
function TBuildTokenList.TryHexNumber(const pcToken: TSourceToken): boolean;
var
  lbHasDecimalSep: boolean;
begin
  Result := False;

  { starts with a $ }
  if Current <> '$' then
    exit;

  pcToken.TokenType  := ttNumber;
  pcToken.SourceCode := Current;
  Consume;
  lbHasDecimalSep := False;

  { concat any subsequent number chars }
  while CharIsHexDigitDot(Current) do
  begin
    // have we got to the dot?
    if (Current = '.') then
    begin
      if CurrentChars(2) = '..' then
        break;

      if lbHasDecimalSep then
        // oops! a second one
        break
      else
        lbHasDecimalSep := True;
    end;

    pcToken.SourceCode := pcToken.SourceCode + Current;
    Consume;
  end;

  Result := True;
end;

{ ~bk 2014.11.01 - Bin numbers are prefixed with % }
function TBuildTokenList.TryBinNumber(const pcToken: TSourceToken): boolean;
begin
  Result := False;

  { starts with a % }
  if Current <> '%' then
    exit;

  pcToken.TokenType  := ttNumber;
  pcToken.SourceCode := Current;
  Consume;

  { concat any subsequent binary chars }
  while CharIsBinDigit(Current) do
  begin
    pcToken.SourceCode := pcToken.SourceCode + Current;
    Consume;
  end;

  Result := True;
end;

{ try the range '..' operator and object access  '.' operator }
function TBuildTokenList.TryDots(const pcToken: TSourceToken): boolean;
begin
  Result := False;

  if Current <> '.' then
    exit;

  pcToken.SourceCode := Current;
  Consume;

  if Current = '.' then
  begin
    pcToken.TokenType  := ttDoubleDot;
    pcToken.SourceCode := pcToken.SourceCode + Current;
    Consume;
  end
  else
    pcToken.TokenType := ttDot;

  Result := True;
end;

function TBuildTokenList.TryPunctuation(const pcToken: TSourceToken): boolean;


  function FollowsPunctuation(const chLast, ch: Char): boolean;
  const
    { These have meanings on thier own and should not be recognised as part of the punc.
     e.g '=(' is not a punctation symbol, but 2 of them ( for e.g. in const a=(3);
     simlarly ');' is 2 puncs }
    UnitaryPunctuation: set of AnsiChar = [
      NativeSingleQuote, '"', '(', ')', '[', ']', '{',
      '#', '$', '_', ';', '@', '^', ','];

    { These can't have anything following them:
    for e.g, catch the case if a=-1 then ...
      where '=-1' should be read as '=' '-1' not '=-' '1'
      Nothing legitimately comes after '=' AFAIK
      also a:=a*-1;
      q:=q--1; // q equals q minus minus-one. It sucks but it compiles so it must be parsed
      etc }
    SingleChars: set of AnsiChar = ['=', '+', '-', '/', '\'];

  begin
    Result := False;

    if (Ord(ch) >= $80) and
      (fbReadCodePageDirective or (fiEffectiveCodePage <> 0)) then
      exit;

    if CharInSet(chLast, UnitaryPunctuation) or CharInSet(ch, UnitaryPunctuation) then
      exit;

    if CharInSet(chLast, SingleChars) then
      exit;

    { '<' or '<' can only be followed by '<', '>' or '='.
     Beware of "if x<-1"
     }
    if CharInSet(chLast, ['<', '>']) and not CharInSet(ch, ['<', '>', '=']) then
      exit;

    // ':' can be followed by '=' only
    if (chLast = ':') and (ch <> '=') then
      exit;

    // * can be followed by another *
    if (chLast = '*') and (ch <> '*') then
      exit;


    // "<<" is the start of two nested generics,
    // likewise '>>' is not an operator, it is two "end-of-generic" signs in sucession
    if (chLast = '<') and (ch = '<') then
      exit;
    if (chLast = '>') and (ch = '>') then
      exit;


    Result := CharIsPuncChar(ch);
  end;

var
  leWordType:  TWordType;
  leTokenType: TTokenType;
  lcLast:      Char;
begin
  Result := False;

  if not CharIsPuncChar(Current) then
    exit;

  pcToken.TokenType := ttPunctuation;
  lcLast := Current;
  pcToken.SourceCode := lcLast;
  Consume;

  { concat any subsequent punc chars }
  while FollowsPunctuation(lcLast, Current) do
  begin
    lcLast := Current;
    pcToken.SourceCode := pcToken.SourceCode + lcLast;
    Consume;
  end;

  { try to recognise the punctuation as an operator }
  TypeOfToken(pcToken.SourceCode, leWordType, leTokenType);
  if leTokenType <> ttUnknown then
    pcToken.TokenType := leTokenType;

  Result := True;
end;

function TBuildTokenList.TrySingleCharToken(const pcToken: TSourceToken): boolean;
begin
  Result := False;

  pcToken.TokenType := TypeOfToken(Current);
  if pcToken.TokenType <> ttUnknown then
  begin
    pcToken.SourceCode := Current;
    Consume;
    Result := True;
  end;
end;

function TBuildTokenList.BuildTokenList: TSourceTokenList;
const
  UPDATE_INTERVAL = 4096; // big increments here, this goes faster than parsing
var
  lcList:    TSourceTokenList;
  lcNew:     TSourceToken;
  {$IFNDEF COMMAND_LINE}
  liCounter: integer;
  {$ENDIF}
begin
  Assert(SourceCode <> '');
  fiEffectiveCodePage := fiSourceCodePage;
  fiDeclaredCodePage := 0;
  fiConditionalDepth := 0;
  fbNonAsciiCode := False;
  fbConditionalCodePage := False;
  if (fiEffectiveCodePage <> 0) and (fiEffectiveCodePage <> Windows1252CodePage) and
    (fiEffectiveCodePage <> Utf8CodePage) then
    raise Exception.CreateFmt('Unsupported source code page: %d', [fiEffectiveCodePage]);

  {$IFNDEF COMMAND_LINE}
  liCounter := 0;
  {$ENDIF}
  lcList    := TSourceTokenList.Create;

  try
    while not EndOfFile do
    begin
      lcNew := GetNextToken;
      lcList.Add(lcNew);
      if fbReadCodePageDirective and (lcNew.TokenType = ttComment) then
        ReadEncodingDirective(lcNew);
    end;
    if fbConditionalCodePage and fbNonAsciiCode then
      raise Exception.Create('Conditional source code page is ambiguous for non-ASCII code');
    if fbReadCodePageDirective and (fiEffectiveCodePage = Utf8CodePage) and
      not IsValidUtf8(fsSourceCode) then
      raise Exception.Create('Invalid UTF-8 in source with declared code page');
    Result := lcList;
  except
    while not lcList.EOF do
      lcList.Extract.Free;
    lcList.Free;
    raise;
  end;
end;

function TBuildTokenList.Current: Char;
begin
  if fiCurrentIndex > Length(fsSourceCode) then
    Result := #0
  else
    Result := fsSourceCode[fiCurrentIndex];
end;

function TBuildTokenList.CurrentChars(const piCount: integer): String;
begin
  Result := Copy(fsSourceCode, fiCurrentIndex, piCount);
end;

function TBuildTokenList.ForwardChar(const piOffset: integer): Char;
begin
  if EndOfFileAfter(piOffset) then
    Result := #0
  else
    Result := fsSourceCode[fiCurrentIndex + piOffset];
end;

function TBuildTokenList.ForwardChars(const piOffset, piCount: integer): String;
begin
  Result := Copy(fsSourceCode, fiCurrentIndex + piOffset, piCount);
end;


procedure TBuildTokenList.Consume(const piCount: integer);
begin
  inc(fiCurrentIndex, piCount);
end;

function TBuildTokenList.EndOfFile: boolean;
begin
  Result := fiCurrentIndex > Length(fsSourceCode);
end;

function TBuildTokenList.EndOfFileAfter(const piChars: integer): boolean;
begin
  Result := (fiCurrentIndex + piChars) > Length(fsSourceCode);
end;

end.
