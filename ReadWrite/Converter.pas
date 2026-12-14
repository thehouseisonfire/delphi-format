{(*}
(*------------------------------------------------------------------------------
 Delphi Code formatter source code

The Original Code is Converter.pas, released April 2000.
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

unit Converter;

{
  5 July 2004
  Rewrote as a simpler sting->string converter.
  For file or ide, there will be wrapper classes not subclasses.
  Wrappers will also support the interface IConvert
}

{$I JcfGlobal.inc}

interface

uses
  { delphi } SysUtils, //Controls, Forms,
  { local } ConvertTypes, ParseTreeNode,
  BuildTokenList,
  BuildParseTree, BaseVisitor, SourceToken, SourceTokenList;

type
  TConditionalRegion = record
    FirstToken, LastToken: TSourceToken;
    Text: string;
  end;

  TConverter = class(TObject)
  private
    { the strings for the in and out code }
    fsInputCode, fsOutputCode: String;
    fsFileName: String;
    FConditionalRegions: array of TConditionalRegion;
    FRegionIndex: Integer;
    FInsideConditional: Boolean;

    { classes to lex and parse the source }
    fcTokeniser:      TBuildTokenList;
    fcBuildParseTree: TBuildParseTree;

    { used for testing - just run 1 process }
    fcSingleProcess: TTreeNodeVisitorType;

    { state }
    fiTokenCount:     Integer;
    fbConvertError:   Boolean;
    fOnStatusMessage: TStatusMessageProc;

    { false for commandline UI - don't put up a parse fail dialog
      This could be in  batch file on a server }
    fbGuiMessages: Boolean;

    {$IFNDEF COMMAND_LINE}
    leOldCursor: TCursor;
    {$ENDIF}

    procedure CaptureUnselectedRegions(const TokenList: TSourceTokenList);
    function GetOnStatusMessage: TStatusMessageProc;
    procedure SetOnStatusMessage(const Value: TStatusMessageProc);

    procedure SendExceptionMessage(const pe: Exception);
    { call this to report the current state of the proceedings }
    procedure SendStatusMessage(const psUnit, psMessage: String; const peMessageType: TStatusMessageType; const piY, piX: Integer);
    function GetRoot: TParseTreeNode;

    { this does the reformatting. Virtual method so can be overriden for testing }
    procedure ApplyProcesses;
    procedure ApplySingleProcess;

  public
    constructor Create;
    destructor Destroy; override;

    procedure Clear;
    procedure SetSourceEncoding(const piCodePage: Integer; const pbReadDirective: Boolean);
    procedure Convert;
    procedure ConvertPart(const piStartIndex, piEndIndex: Integer);

    procedure CollectOutput(const pcRoot: TParseTreeNode);

    property InputCode: String read fsInputCode write fsInputCode;
    property OutputCode: String read fsOutputCode write fsOutputCode;
    property FileName: String read fsFileName write fsFileName;

    property TokenCount: Integer read fiTokenCount;
    property ConvertError: Boolean read fbConvertError;
    property GuiMessages: Boolean read fbGuiMessages write fbGuiMessages;

    property Root: TParseTreeNode read GetRoot;

    property OnStatusMessage: TStatusMessageProc read GetOnStatusMessage write SetOnStatusMessage;
    property SingleProcess: TTreeNodeVisitorType read fcSingleProcess write fcSingleProcess;
  end;

implementation

uses
  AllProcesses,
  JcfSettings, JcfStringUtils, ParseError, PreProcessorParseTree,
  Tokens, TreeWalker, VisitSetNesting, VisitSetXY;


function StrInsert(const psSub, psMain: String; const piPos: Integer): String;
begin
  Result := StrLeft(psMain, piPos - 1) + psSub + StrRestOf(psMain, piPos);
end;


constructor TConverter.Create;
begin
  inherited;

  { owned objects }
  fcTokeniser      := TBuildTokenList.Create;
  fcTokeniser.FileName := FileName;
  fcBuildParseTree := TBuildParseTree.Create;
  fcSingleProcess  := nil;
  fbGuiMessages    := True; // use Ui to show parse errors by default
end;

destructor TConverter.Destroy;
begin
  FreeAndNil(fcTokeniser);
  FreeAndNil(fcBuildParseTree);

  inherited;
end;

procedure TConverter.Clear;
begin
  fsInputCode     := '';
  fsOutputCode    := '';
  fcSingleProcess := nil;
end;

procedure TConverter.SetSourceEncoding(const piCodePage: Integer; const pbReadDirective: Boolean);
begin
  fcTokeniser.SourceCodePage := piCodePage;
  fcTokeniser.ReadCodePageDirective := pbReadDirective;
end;

procedure TConverter.Convert;
var
  lcTokenList: TSourceTokenList;
begin
  fbConvertError := False;
  fsOutputCode := '';
  fiTokenCount := 0;
  lcTokenList := nil;
  SetLength(FConditionalRegions, 0);
  FRegionIndex := 0;
  FInsideConditional := False;
  {$IFNDEF COMMAND_LINE}
  leOldCursor := Screen.Cursor;
  try { finally normal cursor }
    // this can take a long time for large files
    Screen.Cursor := crHourGlass;
  {$ENDIF}

    try
      try
        fcTokeniser.SourceCode := InputCode;
        fcTokeniser.FileName := FileName;
        fcTokeniser.PreserveLineBreaks := FormatSettings.Returns.PreserveLineBreaks;
        lcTokenList := fcTokeniser.BuildTokenList;
        fiTokenCount := lcTokenList.Count;
        lcTokenList.SetXYPositions(fcTokeniser.PreserveLineBreaks);

        if FormatSettings.PreProcessor.Enabled then
          SelectConditionalBranches(lcTokenList)
        else if FormatSettings.FileSettings.PreserveFileFormat and
          FormatSettings.Returns.PreserveLineBreaks and not FormatSettings.Obfuscate.Enabled then
          CaptureUnselectedRegions(lcTokenList);

        fcBuildParseTree.TokenList := lcTokenList;
        fcBuildParseTree.BuildParseTree;
        Assert(lcTokenList.Count = 0, 'Surplus tokens');

        if GuiMessages then
          fcBuildParseTree.Root.Print('');

        if Assigned(fcSingleProcess) then
          ApplySingleProcess
        else
          ApplyProcesses;

        CollectOutput(fcBuildParseTree.Root);
        if FInsideConditional or (FRegionIndex <> Length(FConditionalRegions)) then
          raise Exception.Create('Conditional region moved during formatting');
        if fcTokeniser.ReadCodePageDirective and
          (fcTokeniser.EffectiveCodePage = Utf8CodePage) and not IsValidUtf8(fsOutputCode) then
          raise Exception.Create('Formatting produced invalid UTF-8');
      except
        on E: Exception do
        begin
          fbConvertError := True;
          SendExceptionMessage(E);
        end;
      end;
    finally
      SetLength(FConditionalRegions, 0);
      fcBuildParseTree.TokenList := nil;
      fcBuildParseTree.Clear;
      if lcTokenList <> nil then
      begin
        // Extracted tokens belong to the tree. Free the ones still in the list.
        while not lcTokenList.EOF do
          lcTokenList.Extract.Free;
        lcTokenList.Free;
      end;
    end;

  {$IFNDEF COMMAND_LINE}
  finally
    Screen.Cursor := leOldCursor;
  end;
  {$ENDIF}
end;

{ this is what alters the code (in parse tree form) from source to output }
procedure TConverter.ApplyProcesses;
var
  lcProcess: TAllProcesses;
begin
  lcProcess := TAllProcesses.Create;
  try
    lcProcess.OnMessage := SendStatusMessage;

    lcProcess.Execute(fcBuildParseTree.Root);
  finally
    lcProcess.Free;
  end;
end;

procedure TConverter.ApplySingleProcess;
var
  lcProcess:    TBaseTreeNodeVisitor;
  lcTreeWalker: TTreeWalker;
begin
  lcTreeWalker := TTreeWalker.Create;
  try
    // apply a visit setXY first
    lcProcess := TVisitSetXY.Create;
    try
      lcTreeWalker.Visit(GetRoot, lcProcess);
    finally
      lcProcess.Free;
    end;

    // and set up nesting levels
    lcProcess := TVisitSetNestings.Create;
    try
      lcTreeWalker.Visit(GetRoot, lcProcess);
    finally
      lcProcess.Free;
    end;

    // then apply the process
    lcProcess := SingleProcess.Create;
    try
      lcTreeWalker.Visit(GetRoot, lcProcess);
    finally
      lcProcess.Free;
    end;
  finally
    lcTreeWalker.Free;
  end;
end;

function TConverter.GetRoot: TParseTreeNode;
begin
  Result := fcBuildParseTree.Root;
end;

procedure TConverter.CaptureUnselectedRegions(const TokenList: TSourceTokenList);
var
  I, Depth, Offset, StartOffset, Region: Integer;
  Token, First: TSourceToken;
begin
  Depth := 0;
  Offset := 1;
  StartOffset := 0;
  First := nil;
  for I := 0 to TokenList.Count - 1 do
  begin
    Token := TokenList.SourceTokens[I];
    if Token.CommentStyle = eCompilerDirective then
    begin
      Token.GeneratePreProcessorData;
      case Token.PreprocessorSymbol of
        ppIfDef, ppIfNotDef, ppIfOpt, ppIfExpr:
          begin
            if Depth = 0 then
            begin
              StartOffset := Offset;
              First := Token;
            end;
            Inc(Depth);
          end;
        ppEndIf, ppIfEnd:
          begin
            if Depth = 0 then
              raise TEParseError.Create('Unexpected conditional compilation terminator', Token);
            Dec(Depth);
            if Depth = 0 then
            begin
              Region := Length(FConditionalRegions);
              SetLength(FConditionalRegions, Region + 1);
              FConditionalRegions[Region].FirstToken := First;
              FConditionalRegions[Region].LastToken := Token;
              FConditionalRegions[Region].Text := Copy(InputCode, StartOffset,
                Offset - StartOffset + Length(Token.SourceCode));
            end;
          end;
        ppElse, ppElseIf:
          if Depth = 0 then
            raise TEParseError.Create('Conditional compilation alternative outside a branch', Token);
      end;
    end;
    Inc(Offset, Length(Token.SourceCode));
  end;
  if Depth <> 0 then
    raise TEParseError.Create('Missing conditional compilation terminator', First);
end;

procedure TConverter.CollectOutput(const pcRoot: TParseTreeNode);
var
  I: Integer;
begin
  Assert(pcRoot <> nil);
  if pcRoot is TSourceToken then
  begin
    if FRegionIndex < Length(FConditionalRegions) then
      with FConditionalRegions[FRegionIndex] do
      begin
        if pcRoot = FirstToken then
        begin
          fsOutputCode := fsOutputCode + Text;
          FInsideConditional := True;
        end;
        if FInsideConditional then
        begin
          if pcRoot = LastToken then
          begin
            FInsideConditional := False;
            Inc(FRegionIndex);
          end;
          Exit;
        end;
      end;
    fsOutputCode := fsOutputCode + TSourceToken(pcRoot).SourceCode;
  end
  else
    for I := 0 to pcRoot.ChildNodeCount - 1 do
      CollectOutput(pcRoot.ChildNodes[I]);
end;

function TConverter.GetOnStatusMessage: TStatusMessageProc;
begin
  Result := fOnStatusMessage;
end;

procedure TConverter.SetOnStatusMessage(const Value: TStatusMessageProc);
begin
  fOnStatusMessage := Value;
end;

procedure TConverter.SendExceptionMessage(const pe: Exception);
var
  lsMessage:     String;
  liX, liY:      Integer;
  leParseError:  TEParseError;
  leMessageType: TStatusMessageType;
begin
  lsMessage := 'Exception ' + pe.ClassName +
    '  ' + pe.Message;

  if pe is TEParseError then
  begin
    leParseError := TEParseError(pe);
    if leParseError.TokenMessage <> '' then
      lsMessage := lsMessage + NativeLineBreak + 'Near ' + leParseError.TokenMessage;
    liX := leParseError.XPosition;
    liY := leParseError.YPosition;
    leMessageType := mtParseError;
  end
  else
  begin
    liX := -1;
    liY := -1;
    leMessageType := mtException;
  end;

  SendStatusMessage('', lsMessage, leMessageType, liY, liX);
end;

procedure TConverter.SendStatusMessage(const psUnit, psMessage: String; const peMessageType: TStatusMessageType; const piY, piX: Integer);
begin
  if Assigned(fOnStatusMessage) then
    fOnStatusMessage(psUnit, psMessage, peMessageType, piY, piX);
end;

procedure TConverter.ConvertPart(const piStartIndex, piEndIndex: Integer);
const
  FORMAT_START = '{<JCF_!*$>}';
  FORMAT_END   = '{</JCF_!*$>}';
var
  liRealInputStart, liRealInputEnd: Integer;
  liOutputStart, liOutputEnd: Integer;
  lsNewOutput: String;
begin
  Assert(piStartIndex >= 0);
  Assert(piEndIndex >= piStartIndex);
  Assert(piEndIndex <= Length(InputCode));

  { round to nearest end of line }
  liRealInputStart := piStartIndex;
  liRealInputEnd   := piEndIndex;

  { get to the start of the line }
  while (liRealInputStart > 1) and (not CharIsReturn(InputCode[liRealInputStart - 1])) do
    Dec(liRealInputStart);

  { get to the start of the next line }
  while (liRealInputEnd < Length(InputCode)) and (not CharIsReturn(InputCode[liRealInputEnd])) do
    Inc(liRealInputEnd);
  while (liRealInputEnd < Length(InputCode)) and (CharIsReturn(InputCode[liRealInputEnd])) do
    Inc(liRealInputEnd);

  { put markers into the input }
  fsInputCode := StrInsert(FORMAT_END, fsInputCode, liRealInputEnd);
  fsInputCode := StrInsert(FORMAT_START, fsInputCode, liRealInputStart);

  Convert;

  { locate the markers in the output,
    and replace before and after }
  liOutputStart := Pos(FORMAT_START, fsOutputCode) + Length(FORMAT_START);
  liOutputEnd   := Pos(FORMAT_END, fsOutputCode);


  { splice }
  lsNewOutput := StrLeft(fsInputCode, liRealInputStart - 1);
  lsNewOutput := lsNewOutput + Copy(fsOutputCode, liOutputStart, (liOutputEnd - liOutputStart));
  lsNewOutput := lsNewOutput + StrRestOf(fsInputCode, liRealInputEnd + Length(FORMAT_START) + Length(FORMAT_END));

  fsOutputCode := lsNewOutput;
end;

end.
