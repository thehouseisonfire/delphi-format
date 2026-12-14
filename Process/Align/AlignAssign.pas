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

uses Classes, SourceToken, AlignBase, SwitchableVisitor, ParseTreeNode, Tokens;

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

  TAlignExistingSeparators = class(TSwitchableVisitor)
  private
    fiLastGroupLine: Integer;
    function AlignmentItem(const Token: TSourceToken): TParseTreeNode;
    procedure AlignDeclarationGroup(const Group: TList; const FormalParams: Boolean);
    function NextDeclarationSeparator(const Token: TSourceToken;
      const Item: TParseTreeNode): TSourceToken;
  protected
    feSeparator: TTokenType;
    function EnabledVisitSourceToken(const pcNode: TObject): Boolean; override;
  end;

  TAlignExistingAssignments = class(TAlignExistingSeparators)
  public
    constructor Create; override;
  end;

  TAlignExistingDeclarationColons = class(TAlignExistingSeparators)
  public
    constructor Create; override;
  end;

  TAlignExistingConstantEquals = class(TAlignExistingSeparators)
  public
    constructor Create; override;
  end;

implementation

uses
  { local}
  Math, FormatFlags, JcfSettings, TokenUtils, ParseTreeNodeType;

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
  feSeparator := ttAssign;
  FormatFlags := FormatFlags + [eAlignAssign];
end;

constructor TAlignExistingDeclarationColons.Create;
begin
  inherited;
  feSeparator := ttColon;
  FormatFlags := [eAllFormat, eAlignVars, eAlignField, eAlignConst];
end;

constructor TAlignExistingConstantEquals.Create;
begin
  inherited;
  feSeparator := ttEquals;
  FormatFlags := [eAllFormat, eAlignConst];
end;

function TAlignExistingSeparators.AlignmentItem(const Token: TSourceToken): TParseTreeNode;
var
  Item: TParseTreeNode;
  LineStart, ItemStart, Prev: TSourceToken;
begin
  Result := nil;
  Item := Token.Parent;
  case feSeparator of
    ttAssign:
      begin
        if not (Token.TokenType in AssignmentDirectives) or (Item.NodeType <> nAssignment) then
          Exit;
        Item := Item.Parent;
        if (Item.NodeType <> nStatement) or (Item.Parent.NodeType <> nStatementList) then
          Exit;
      end;
    ttColon:
      if (Token.TokenType <> ttColon) or
        not (Item.NodeType in [nVarDecl, nConstDecl, nFieldDeclaration, nFormalParam]) then
        Exit;
    ttEquals:
      if (Token.TokenType <> ttEquals) or (Item.NodeType <> nConstDecl) then
        Exit;
  end;

  LineStart := Token.OriginalLineStart;
  if (LineStart = nil) or (LineStart.YPosition <> Token.YPosition) or
    not IsFirstSolidTokenOnLine(LineStart) then
    Exit;

  ItemStart := TSourceToken(Item.FirstSolidLeaf);
  if (ItemStart = nil) or (ItemStart.YPosition <> Token.YPosition) or
    (ItemStart.OriginalLineStart <> LineStart) then
    Exit;
  // The first formal parameter can share the heading's line.
  if (LineStart <> ItemStart) and ((Item.NodeType <> nFormalParam) or
    (ItemStart.PriorSolidToken <> Item.Parent.FirstSolidLeaf)) then
    Exit;

  // An inline comment can prevent the indenter from moving the line.
  Prev := LineStart.PriorTokenWithExclusions([ttWhiteSpace]);
  if (Prev = nil) or (Prev.TokenType = ttReturn) then
    Result := Item;
end;

function TAlignExistingSeparators.NextDeclarationSeparator(const Token: TSourceToken;
  const Item: TParseTreeNode): TSourceToken;
var
  Next, Last: TSourceToken;
  Error: string;
  Flags: TFormatFlags;
  Enabled: Boolean;
begin
  Result := nil;
  Last := Token;
  Next := Token.NextSolidTokenOrComment;
  // A declaration can continue on several lines before its next sibling.
  while (Next <> nil) and ((Next.YPosition = Last.YPosition) or
    ((feSeparator <> ttAssign) and Next.HasParentNode(Item))) do
  begin
    if Next.TokenType = ttComment then
    begin
      if (Next.CommentStyle = eCompilerDirective) or
        ReadCommentJcfFlags(Next.SourceCode, Error, Flags, Enabled) then
        Exit;
    end
    else
      Last := Next;
    Next := Next.NextSolidTokenOrComment;
  end;
  while (Next <> nil) and (Next.YPosition = Last.YPosition + 1) and
    (Next.OriginalYPosition = Last.OriginalYPosition + 1) and (Next.TokenType <> ttComment) do
  begin
    if AlignmentItem(Next) <> nil then
    begin
      Result := Next;
      Exit;
    end;
    Next := Next.NextSolidTokenOrComment;
  end;
end;

procedure TAlignExistingSeparators.AlignDeclarationGroup(const Group: TList;
  const FormalParams: Boolean);
var
  I, FirstStart, Offset, MinOffset, MaxOffset: Integer;
  Token, ItemStart: TSourceToken;
begin
  if Group.Count < 2 then
    Exit;

  // Spacing has already normalized each separator. Base the group on its
  // natural widths, so an old column (or a missing gap) cannot set the target.
  FirstStart := TSourceToken(TSourceToken(Group[0]).Parent.FirstSolidLeaf).OriginalXPosition;
  MinOffset := MaxInt;
  MaxOffset := 0;
  for I := 0 to Group.Count - 1 do
  begin
    Token := TSourceToken(Group[I]);
    ItemStart := TSourceToken(Token.Parent.FirstSolidLeaf);
    // Hanging parameter starts can have different anchors. Use compact
    // separators for the entire list section in that case.
    if FormalParams and (ItemStart.OriginalXPosition <> FirstStart) then
      Exit;
    Offset := Token.XPosition - ItemStart.XPosition;
    MinOffset := Min(MinOffset, Offset);
    MaxOffset := Max(MaxOffset, Offset);
  end;

  if (MaxOffset - MinOffset > FormatSettings.Align.MaxVariance) or
    (MaxOffset + 1 > FormatSettings.Align.MaxColumn) then
    Exit;

  for I := 0 to Group.Count - 1 do
  begin
    Token := TSourceToken(Group[I]);
    ItemStart := TSourceToken(Token.Parent.FirstSolidLeaf);
    Offset := Token.XPosition - ItemStart.XPosition;
    if Offset < MaxOffset then
      InsertSpacesBefore(Token, MaxOffset - Offset);
  end;
end;

function TAlignExistingSeparators.EnabledVisitSourceToken(const pcNode: TObject): Boolean;
var
  Token, Current, Prev, ItemStart: TSourceToken;
  Item, CurrentItem: TParseTreeNode;
  Group: TList;
  I, Column, Gap, OriginalOffset, CurrentOffset, Padding: Integer;
  Padded: Boolean;
begin
  Result := False;
  Token := TSourceToken(pcNode);
  if Token.YPosition <= fiLastGroupLine then
    Exit;
  Item := AlignmentItem(Token);
  if Item = nil then
    Exit;

  Column := 0;
  Padded := False;
  Group := TList.Create;
  try
    Current := Token;
    CurrentItem := Item;
    repeat
      Group.Add(Current);
      if feSeparator = ttAssign then
      begin
        ItemStart := TSourceToken(CurrentItem.FirstSolidLeaf);
        CurrentOffset := Current.XPosition - ItemStart.XPosition;
        OriginalOffset := Current.OriginalXPosition - ItemStart.OriginalXPosition;
        Column := Max(Column, Max(CurrentOffset, OriginalOffset));
        Prev := Current.PriorSolidToken;
        Gap := Current.OriginalXPosition - Prev.OriginalXPosition - Length(Prev.SourceCode);
        Padded := Padded or (Gap > 1);
      end;
      fiLastGroupLine := Current.YPosition;
      Current := NextDeclarationSeparator(Current, CurrentItem);
      if Current = nil then
        Break;
      CurrentItem := AlignmentItem(Current);
    until (CurrentItem.NodeType <> Item.NodeType) or (CurrentItem.Parent <> Item.Parent) or
      ((feSeparator = ttAssign) and (Current.OriginalXPosition <> Token.OriginalXPosition));

    if feSeparator <> ttAssign then
      AlignDeclarationGroup(Group, Item.NodeType = nFormalParam)
    else if Padded and (Group.Count > 1) then
      for I := 0 to Group.Count - 1 do
      begin
        Current := TSourceToken(Group[I]);
        ItemStart := TSourceToken(AlignmentItem(Current).FirstSolidLeaf);
        Padding := Column + ItemStart.XPosition - Current.XPosition;
        if Padding > 0 then
          InsertSpacesBefore(Current, Padding);
      end;
  finally
    Group.Free;
  end;
end;

end.
