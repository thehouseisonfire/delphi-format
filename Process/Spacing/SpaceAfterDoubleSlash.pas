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

  TSpaceBeforeInlineComment = class(TSwitchableVisitor)
  protected
    function EnabledVisitSourceToken(const pcNode: TObject): Boolean; override;
  public
    constructor Create; override;
    function IsIncludedInSettings: Boolean; override;
  end;

implementation

uses
  SysUtils, FormatFlags, JcfSettings, JcfStringUtils, SourceToken, Tokens, TokenUtils;

constructor TSpaceAfterDoubleSlash.Create;
begin
  inherited;
  FormatFlags := FormatFlags + [eAddSpace];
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
begin
  Result := False;
  Token := TSourceToken(pcNode);
  if (Token.TokenType <> ttComment) or (Token.CommentStyle <> eDoubleSlash) then
    Exit;

  Text := Token.SourceCode;
  if (Length(Text) <= 2) or CharIsWhiteSpaceNoReturn(Text[3]) then
    Exit;
  if CharInSet(Text[3], Markers) or AnsiSameText(Copy(Text, 3, 4), 'jcf:') then
    Exit;
  if CharInSet(Text[3], Separators) and
    ((Length(Text) = 3) or CharInSet(Text[4], Separators)) then
    Exit;

  Token.SourceCode := '// ' + Copy(Text, 3, MaxInt);
end;

constructor TSpaceBeforeInlineComment.Create;
begin
  inherited;
  FormatFlags := FormatFlags + [eAddSpace];
end;

function TSpaceBeforeInlineComment.IsIncludedInSettings: Boolean;
begin
  Result := FormatSettings.Comments.SpaceBeforeInlineComment;
end;

function TSpaceBeforeInlineComment.EnabledVisitSourceToken(const pcNode: TObject): Boolean;
var
  Token, Prev: TSourceToken;
begin
  Result := False;
  Token := TSourceToken(pcNode);
  if (Token.TokenType <> ttComment) or (Token.CommentStyle = eCompilerDirective) or
    ((Token.CommentStyle = eBracketStar) and (Copy(Token.SourceCode, 1, 3) = '(*$')) then
    Exit;

  Prev := Token.PriorToken;
  if (Prev <> nil) and Prev.IsSolid then
  begin
    InsertSpacesBefore(Token, 1);
    Result := True;
  end;
end;

end.
