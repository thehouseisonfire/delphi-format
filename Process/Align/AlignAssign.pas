{(*}
(*------------------------------------------------------------------------------
 Delphi Code formatter source code

The Original Code is AlignAssign.pas, released April 2000.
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

unit AlignAssign;

{ AFS 3 Feb 2K
 Align the RHS of consecutive assign statements
}

{$I JcfGlobal.inc}

interface

uses SourceToken, AlignBase, SwitchableVisitor;

type

  TAlignAssign = class(TAlignBase)
  private
    // don't align across block nexting levels
    fiStartBlockLevel: integer;
    fiStartCaseLevel: integer;
  protected
    { TokenProcessor overrides }
    function IsTokenInContext(const pt: TSourceToken): boolean; override;

    { AlignStatements overrides }
    function TokenIsAligned(const pt: TSourceToken): boolean; override;
    function TokenEndsStatement(const pt: TSourceToken): boolean; override;
    function TokenEndsAlignment(const pt: TSourceToken): boolean; override;

    procedure ResetState; override;
  public
    constructor Create; override;

    function IsIncludedInSettings: boolean; override;
  end;

  TAlignExistingAssignments = class(TSwitchableVisitor)
  private
    fiLastGroupLine: Integer;
  protected
    function EnabledVisitSourceToken(const pcNode: TObject): Boolean; override;
  public
    constructor Create; override;
  end;

implementation

uses
  { local}
  Classes, Math, Tokens, FormatFlags, JcfSettings, TokenUtils,
  ParseTreeNode, ParseTreeNodeType;

{ TAlignAssign }


constructor TAlignAssign.Create;
begin
  inherited;
  FormatFlags      := FormatFlags + [eAlignAssign];
  fiStartBlockLevel := -1;
  fiStartCaseLevel := -1;
end;

procedure TAlignAssign.ResetState;
begin
  inherited;
  fiStartBlockLevel := -1;
  fiStartCaseLevel  := -1;
end;


{ a token that ends an assign block }
function TAlignAssign.IsIncludedInSettings: boolean;
begin
  Result := (not FormatSettings.Obfuscate.Enabled) and FormatSettings.Align.AlignAssign and
    not FormatSettings.Align.PreserveAssignmentAlignment;
end;

function TAlignAssign.IsTokenInContext(const pt: TSourceToken): boolean;
begin
  Result := InStatements(pt) and pt.HasParentNode(nAssignment);
end;

function TAlignAssign.TokenEndsStatement(const pt: TSourceToken): boolean;
begin
  if pt = nil then
    Result := True
  { only look at solid tokens }
  else if (pt.TokenType in [ttReturn, ttWhiteSpace]) then
    Result := False
  else
    Result := (pt.TokenType = ttSemiColon) or (pt.WordType = wtReservedWord) or
      ( not InStatements(pt));
end;

function TAlignAssign.TokenEndsAlignment(const pt: TSourceToken): boolean;
begin
  // ended by a blank line
  Result := IsBlankLineEnd(pt);
end;

function TAlignAssign.TokenIsAligned(const pt: TSourceToken): boolean;
begin
  { keep the indent - don't align statement of differing indent levels }
  if (fiStartBlockLevel < 0) and (pt.TokenType in AssignmentDirectives) then
    fiStartBlockLevel := BlockLevel(pt);

  if (fiStartCaseLevel < 0) and (pt.TokenType in AssignmentDirectives) then
    fiStartCaseLevel := CaseLevel(pt);

  Result := (pt.TokenType in AssignmentDirectives) and
    (fiStartBlockLevel = BlockLevel(pt)) and (fiStartCaseLevel = CaseLevel(pt));
end;

constructor TAlignExistingAssignments.Create;
begin
  inherited;
  FormatFlags := FormatFlags + [eAlignAssign];
end;

function AssignmentList(const Token: TSourceToken): TParseTreeNode;
var
  Statement: TParseTreeNode;
  LineStart, Prev: TSourceToken;
begin
  Result := nil;
  if not (Token.TokenType in AssignmentDirectives) or not Token.HasParentNode(nAssignment, 1) then
    Exit;
  Statement := Token.Parent.Parent;
  if (Statement.NodeType <> nStatement) or (Statement.Parent.NodeType <> nStatementList) then
    Exit;

  LineStart := Token.OriginalLineStart;
  if (LineStart = nil) or (LineStart <> Statement.FirstSolidLeaf) or
    (LineStart.YPosition <> Token.YPosition) or not IsFirstSolidTokenOnLine(LineStart) then
    Exit;

  // An inline comment can prevent the indenter from moving the statement.
  Prev := LineStart.PriorTokenWithExclusions([ttWhiteSpace]);
  if (Prev = nil) or (Prev.TokenType = ttReturn) then
    Result := Statement.Parent;
end;

function NextLineAssignment(const Token: TSourceToken): TSourceToken;
var
  Next: TSourceToken;
  Error: string;
  Flags: TFormatFlags;
  Enabled: Boolean;
begin
  Result := nil;
  Next := Token.NextSolidTokenOrComment;
  while (Next <> nil) and (Next.YPosition = Token.YPosition) do
  begin
    if (Next.TokenType = ttComment) and
      ((Next.CommentStyle = eCompilerDirective) or
       ReadCommentJcfFlags(Next.SourceCode, Error, Flags, Enabled)) then
      Exit;
    Next := Next.NextSolidTokenOrComment;
  end;
  while (Next <> nil) and (Next.YPosition = Token.YPosition + 1) and
    (Next.TokenType <> ttComment) do
  begin
    if Next.TokenType in AssignmentDirectives then
    begin
      Result := Next;
      Exit;
    end;
    Next := Next.NextSolidTokenOrComment;
  end;
end;

function TAlignExistingAssignments.EnabledVisitSourceToken(const pcNode: TObject): Boolean;
var
  Token, Current, Prev: TSourceToken;
  Statements: TParseTreeNode;
  Group: TList;
  I, Column: Integer;
  Padded: Boolean;
begin
  Result := False;
  Token := TSourceToken(pcNode);
  if Token.YPosition <= fiLastGroupLine then
    Exit;
  Statements := AssignmentList(Token);
  if Statements = nil then
    Exit;

  Column := 0;
  Padded := False;
  Group := TList.Create;
  try
    Current := Token;
    repeat
      Group.Add(Current);
      Column := Max(Column, Current.XPosition - Current.OriginalLineStart.XPosition);
      Column := Max(Column, Current.OriginalXPosition - Current.OriginalLineStart.OriginalXPosition);
      Prev := Current.PriorSolidToken;
      Padded := Padded or (Current.OriginalXPosition > Prev.OriginalXPosition +
        Length(Prev.SourceCode) + 1);
      fiLastGroupLine := Current.YPosition;
      Current := NextLineAssignment(Current);
    until (Current = nil) or (AssignmentList(Current) <> Statements) or
      (Current.OriginalYPosition <> Token.OriginalYPosition + Group.Count) or
      (Current.OriginalXPosition <> Token.OriginalXPosition);

    if Padded and (Group.Count > 1) then
      for I := 0 to Group.Count - 1 do
      begin
        Current := TSourceToken(Group[I]);
        if Column + Current.OriginalLineStart.XPosition > Current.XPosition then
          InsertSpacesBefore(Current, Column + Current.OriginalLineStart.XPosition - Current.XPosition);
      end;
  finally
    Group.Free;
  end;
end;

end.
