unit Capitalisation;

{ AFS 30 December 2002
  visitor to do capitalisation according to settings
}

{(*}
(*------------------------------------------------------------------------------
 Delphi Code formatter source code 

The Original Code is Capitalisation, released May 2003.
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

uses SwitchableVisitor;

type
  TCapitalisation = class(TSwitchableVisitor)
  private
  protected
    function EnabledVisitSourceToken(const pcNode: TObject): Boolean; override;
  public
    constructor Create; override;

    function IsIncludedInSettings: boolean; override;
  end;

implementation

uses
  { system }
  SysUtils,
  { local }
  JcfStringUtils,
  SourceToken, SettingsTypes, Tokens, ParseTreeNodeType,
  JcfSettings, FormatFlags, TokenUtils;

procedure FixCaps(const pct: TSourceToken; const caps: TCapitalisationType);
begin
  if pct = nil then
    exit;
  if (pct.SourceCode = '') or pct.IsEscapedIdentifier then
    exit;

  { if it's covered by specific word caps, then don't touch it
    This was happening with 'true' not coming out as 'True'
    even though specific word caps specifically said it was doing that change
    Capitalisation was changing it back!
  }
  if (FormatSettings.SpecificWordCaps.Enabled) and FormatSettings.SpecificWordCaps.HasWord(pct.SourceCode) then
    exit;

  case caps of
  ctUpper:
    pct.SourceCode := AnsiUpperCase(pct.SourceCode);
  ctLower:
    pct.SourceCode := AnsiLowerCase(pct.SourceCode);
  ctMixed:
    pct.SourceCode := StrSmartCase(AnsiLowerCase(pct.SourceCode), []);
  ctLeaveAlone: ;
  end;
end;

procedure FixCanonicalCaps(const Token: TSourceToken);
const
  BuiltInNames: array[0..61] of string = (
    'AnsiChar', 'AnsiString', 'Boolean', 'Byte', 'ByteBool', 'Cardinal', 'Char',
    'Comp', 'Currency', 'Double', 'Extended', 'Int8', 'Int16', 'Int32', 'Int64',
    'Integer', 'IntPtr', 'LongBool', 'LongInt', 'LongWord', 'NativeInt', 'NativeUInt',
    'OleVariant', 'PAnsiChar', 'PAnsiString', 'PChar', 'Pointer', 'PShortString',
    'PString', 'PUCS2Char', 'PUCS4Char', 'PUnicodeString', 'PWideChar',
    'PWideString', 'PUTF8String', 'PRawByteString', 'RawByteString', 'Real',
    'Real48', 'ShortInt', 'ShortString', 'Single', 'SmallInt', 'String', 'Text',
    'TextFile', 'UCS2Char', 'UCS4Char', 'UCS4String', 'UInt8', 'UInt16', 'UInt32', 'UInt64',
    'UIntPtr', 'UnicodeString', 'UTF8Char', 'UTF8String', 'Variant', 'WideChar', 'WideString', 'Word', 'WordBool');
var
  I: Integer;
  Name, Qualifier: TSourceToken;
  IsTypeName: Boolean;
begin
  if (Token.ParsedWordRole = pwrUnclassified) or Token.IsEscapedIdentifier then
    Exit;

  // Keep the assembler body byte-for-byte in the casing pass.
  if IsInsideAsm(Token) and not
    ((Token.TokenType in [ttAsm, ttEnd]) and Token.HasParentNode(nAsm, 1)) then
    Exit;

  if (Token.ParsedWordRole = pwrGrammar) then
    case Token.WordType of
    wtReservedWord, wtReservedWordDirective, wtOperator:
      Token.SourceCode := LowerCase(Token.SourceCode);
    wtBuiltInConstant:
      case Token.TokenType of
      ttNil: Token.SourceCode := 'nil';
      ttTrue: Token.SourceCode := 'True';
      ttFalse: Token.SourceCode := 'False';
      end;
    end;

  IsTypeName := (Token.WordType = wtBuiltInType) and (Token.ParsedWordRole = pwrGrammar);
  if Token.HasParentNode(nIdentifier, 1) and Token.HasParentNode(nType, 2) then
  begin
    // A bare name in a type production can be predefined without being a lexer keyword.
    Name := Token.PriorSolidToken;
    if (Name <> nil) and (Name.TokenType = ttDot) then
    begin
      Qualifier := Name.PriorSolidToken;
      IsTypeName := (Qualifier <> nil) and SameText(Qualifier.SourceCode, 'System') and
        ((Qualifier.PriorSolidToken = nil) or (Qualifier.PriorSolidToken.TokenType <> ttDot));
    end
    else
    begin
      Name := Token.NextSolidToken;
      IsTypeName := (Name = nil) or not (Name.TokenType in [ttDot, ttColon]);
    end;
  end;

  if IsTypeName then
    for I := Low(BuiltInNames) to High(BuiltInNames) do
      if SameText(Token.SourceCode, BuiltInNames[I]) then
      begin
        Token.SourceCode := BuiltInNames[I];
        Break;
      end;
end;

function TCapitalisation.IsIncludedInSettings: boolean;
begin
  Result := FormatSettings.Caps.Enabled;
end;

constructor TCapitalisation.Create;
begin
  inherited;
  FormatFlags := FormatFlags + [eCapsReservedWord];
end;

function TCapitalisation.EnabledVisitSourceToken(const pcNode: TObject): Boolean;
var
  lcSourceToken: TSourceToken;
begin
  Result := False;
  lcSourceToken := TSourceToken(pcNode);
  if FormatSettings.Caps.Canonical then
  begin
    FixCanonicalCaps(lcSourceToken);
    Exit;
  end;

  if IsInsideAsm(lcSourceToken) then
  begin
    // underneath an "asm" node - use asm caps on opcode and params
    if HasAsmCaps(lcSourceToken) then
      FixCaps(lcSourceToken, FormatSettings.SetAsm.Capitalisation);
  end
  else
    case lcSourceToken.WordType of
    wtReservedWord:
      FixCaps(lcSourceToken, FormatSettings.Caps.ReservedWords);

    wtReservedWordDirective:
      if IsDirectiveInContext(lcSourceToken) then
        FixCaps(lcSourceToken, FormatSettings.Caps.Directives);

    wtBuiltInConstant:
      FixCaps(lcSourceToken, FormatSettings.Caps.Constants);
    wtOperator:
      FixCaps(lcSourceToken, FormatSettings.Caps.Operators);
    wtBuiltInType:
      FixCaps(lcSourceToken, FormatSettings.Caps.Types);
    end;

end;

end.
