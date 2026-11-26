unit SpaceAfterDoubleSlash;

{(*}
(*------------------------------------------------------------------------------
 Delphi Code formatter source code

The Original Code is JEDI Code Formatter.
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
  TSpaceAfterDoubleSlash = class(TSwitchableVisitor)
  protected
    function EnabledVisitSourceToken(const pcNode: TObject): Boolean; override;
  public
    constructor Create; override;
    function IsIncludedInSettings: Boolean; override;
  end;

implementation

uses
  SysUtils, FormatFlags, JcfSettings, JcfStringUtils, SourceToken, Tokens;

constructor TSpaceAfterDoubleSlash.Create;
begin
  inherited;
  FormatFlags := FormatFlags + [eAddSpace, eRemoveSpace];
end;

function TSpaceAfterDoubleSlash.IsIncludedInSettings: Boolean;
begin
  Result := FormatSettings.Comments.SpaceAfterDoubleSlash;
end;

function TSpaceAfterDoubleSlash.EnabledVisitSourceToken(const pcNode: TObject): Boolean;
const
  Markers: set of AnsiChar = ['/', '!', '<', '>', '@', '$', '#', '%', '{'];
  Separators: set of AnsiChar = ['-', '=', '*', '_', '~', '+', '|', '.', ':'];
var
  Token: TSourceToken;
  Text: string;
  BodyStart: Integer;
begin
  Result := False;
  Token := TSourceToken(pcNode);
  if (Token.TokenType <> ttComment) or (Token.CommentStyle <> eDoubleSlash) then
    Exit;

  Text := Token.SourceCode;
  BodyStart := 3;
  while (BodyStart <= Length(Text)) and CharInSet(Text[BodyStart], [NativeSpace, NativeTab]) do
    Inc(BodyStart);

  if BodyStart > Length(Text) then
    Exit;
  if CharInSet(Text[BodyStart], Markers) or AnsiSameText(Copy(Text, BodyStart, 4), 'jcf:') then
    Exit;
  if CharInSet(Text[BodyStart], Separators) and
    ((BodyStart = Length(Text)) or CharInSet(Text[BodyStart + 1], Separators)) then
    Exit;

  if (BodyStart <> 4) or (Text[3] <> NativeSpace) then
    Token.SourceCode := '// ' + Copy(Text, BodyStart, MaxInt);
end;

end.
