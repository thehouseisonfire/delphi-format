unit FileConverter;

{(*}
(*------------------------------------------------------------------------------
 Delphi Code formatter source code

The Original Code is Converter.pas, released January 2001.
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

{$I ..\Include\JcfGlobal.inc}

interface

uses
  { delphi } Classes,
  { local } Converter,
  ConvertTypes;

{ AFS 7 July 04
  rewrote this as a wrapper for the string->string converter
  So basically it deals with file issues
  and delegates the convertion to the wrapped TConverter
}


type

  TFileConverter = class(TObject)
  private
    { the string-> string converter }
    fcConverter: TConverter;

    { state }
    fOnStatusMessage: TStatusMessageProc;
    peBackupMode: TBackupMode;
    peSourceMode: TSourceMode;

    { properties }
    fsInput: string;
    fsOutput: string;
    fsOriginalFileName: string;
    fsOutFileName: string;
    fbYesAll: boolean;
    fbGuiMessages: Boolean;
    fbAbort: boolean;
    fbFileError: Boolean;
    fiConvertCount: integer;

    procedure SendStatusMessage(const psUnit, psMessage: string;
      const peMessageType: TStatusMessageType;
      const piY, piX: integer);

    procedure GetFileNames(const psDir: string; psFiles: TStrings);
    procedure GetDirNames(const psDir: string; psFiles: TStrings);

    function GetOnStatusMessage: TStatusMessageProc;
    procedure SetOnStatusMessage(const Value: TStatusMessageProc);
    procedure FinalSummary;

    function PreProcessChecks(const psInputFileName: string): boolean;

  protected
    function OriginalFileName: string;

    procedure ProcessDirectory(const psDir: string);

  public
    constructor Create;
    destructor Destroy; override;

    procedure ProcessFile(const psInputFileName, psOutputFileName: string);

    procedure Convert;
    procedure Clear;

    function ConvertError: Boolean;
    function TokenCount: integer;


    property BackupMode: TBackupMode read peBackupMode write peBackupMode;
    property SourceMode: TSourceMode read peSourceMode write peSourceMode;
    property Input: string read fsInput write fsInput;
    property Output: string read fsOutput write fsOutput;

    property YesAll: boolean read fbYesAll write fbYesAll;
    property GuiMessages: Boolean read fbGuiMessages write fbGuiMessages;

    property Abort: boolean read fbAbort write fbAbort;

    // details of the last file converted
    property OutFileName: string read fsOutFileName;

    property OnStatusMessage: TStatusMessageProc read GetOnStatusMessage write SetOnStatusMessage;
  end;

implementation

uses
  { delphi }
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  {$IFDEF UNIX}BaseUnix,{$ENDIF}
  SysUtils,
  { local }
  JcfStringUtils, JcfSystemUtils,
  JcfMiscFunctions, JcfSettings, JcfUnicodeFiles, SettingsTypes;

constructor TFileConverter.Create;
begin
  inherited;
  fcConverter := TConverter.Create;
  fcConverter.OnStatusMessage := SendStatusMessage;
end;

destructor TFileConverter.Destroy;
begin
  FreeAndNil(fcConverter);
  inherited;
end;

function TFileConverter.PreProcessChecks(const psInputFileName: string): boolean;
var
  lsTemp: string;
begin
  Result := False;

  if psInputFileName = '' then
  begin
    SendStatusMessage('', 'Select a file', mtInputError, -1, -1);
    exit;
  end;

  if not FileExists(psInputFileName) then
  begin
    SendStatusMessage(psInputFileName,
      'The file "' + psInputFileName + '" does not exist',
      mtInputError, -1, -1);
    exit;
  end;

  if FileGetSize(psInputFileName) < 1 then
  begin
    SendStatusMessage(psInputFileName, 'The file "' + psInputFileName + '" is empty',
      mtInputError,
      -1, -1);
    exit;
  end;

  if (SourceMode <> fmSingleFile) then
    lsTemp := PathExtractFileNameNoExt(psInputFileName);

  { all kinds of chaos ensues if you work with readonly files,
    for e.g. you can rename them to .bak, but on the next run you will be unable to delete the old .bak files.
    They are only safe when the source is read not written, ie "output to separate file" backup mode
  }
  if (BackupMode <> cmSeparateOutput) and (FileIsReadOnly(psInputFileName)) then
  begin
    WriteLn(ErrOutput, 'File: ' + psInputFileName + ' cannot be processed as it is read only');
    exit;
  end;

  result := True;
end;

procedure TFileConverter.ProcessFile(const psInputFileName, psOutputFileName: string);

  function GetOutputFileName(const psIn, psOut: string;
    peMode: TBackupMode): string;
  var
    lsExt: string;
    liMainFileNameLength: integer;
  begin
    if PathExtractFileNameNoExt(psIn) = '' then
    begin
      Result := '';
      exit;
    end;

    if (peMode = cmInPlace) then
      Result := ''
    else if peMode in [cmInPlaceWithBackup, cmSeparateOutput] then
    begin
      lsExt  := ExtractFileExt(psIn);
      liMainFileNameLength := Length(psIn) - Length(lsExt);
      Result := StrLeft(psIn, liMainFileNameLength);

      if peMode = cmInPlaceWithBackup then
        Result := Result + '.' + 'bak' + lsExt
      else
        if psOutputFileName <> '' then
          Result := psOutputFileName
        else
          Result := Result + '.' + 'fmt' + lsExt;
    end
    else
      raise Exception.Create('TCodeFormatSettings.Output: bad backup mode ');
  end;

  function StagingFileName(const psTarget: string): string;
  var
    lsDirectory: string;
    {$IFDEF MSWINDOWS}
    Buffer: array[0..MAX_PATH] of Char;
    {$ENDIF}
  begin
    lsDirectory := ExtractFilePath(ExpandFileName(psTarget));
    {$IFDEF MSWINDOWS}
    if Windows.GetTempFileName(PChar(lsDirectory), PChar('jcf'), 0, @Buffer[0]) = 0 then
      RaiseLastOSError;
    Result := PChar(@Buffer[0]);
    {$ELSE}
    Result := GetTempFileName(lsDirectory, 'jcf');
    {$ENDIF}
  end;

  procedure ReplaceOutput(const psTemp, psTarget, psPermissionSource: string);
  {$IFDEF UNIX}
  var
    Info: Stat;
  {$ENDIF}
  begin
    {$IFDEF UNIX}
    if (fpLStat(PChar(psTarget), Info) = 0) and not fpS_ISREG(Info.st_mode) then
      raise Exception.Create('Output is not a regular file: ' + psTarget);
    if (fpStat(PChar(psPermissionSource), Info) = 0) and
      (fpChmod(PChar(psTemp), Info.st_mode and &777) <> 0) then
      RaiseLastOSError;
    {$ENDIF}
    {$IFDEF MSWINDOWS}
    if not MoveFileEx(PChar(psTemp), PChar(psTarget), MOVEFILE_REPLACE_EXISTING) then
    {$ELSE}
    if not RenameFile(psTemp, psTarget) then
    {$ENDIF}
      RaiseLastOSError;
  end;

  procedure WriteBackup(const psBackup: string);
  var
    lsTemp: string;
    lcSource, lcBackup: TFileStream;
  begin
    lsTemp := StagingFileName(psBackup);
    try
      lcSource := TFileStream.Create(psInputFileName, fmOpenRead or fmShareDenyWrite);
      try
        lcBackup := TFileStream.Create(lsTemp, fmCreate);
        try
          lcBackup.CopyFrom(lcSource, lcSource.Size);
        finally
          lcBackup.Free;
        end;
      finally
        lcSource.Free;
      end;
      ReplaceOutput(lsTemp, psBackup, psInputFileName);
    finally
      if FileExists(lsTemp) then
        DeleteFile(lsTemp);
    end;
  end;

var
  lsOut, lsTemp, lsSourceCode: string;
  lbPreserveFileFormat: Boolean;
  leContentType: TFileContentType;
  leSourceReturns, lePreviousReturns: TReturnChars;
begin
  if not PreProcessChecks(psInputFileName) then
  begin
    fbFileError := True;
    Exit;
  end;

  SendStatusMessage(psInputFileName, 'Formatting file ' + psInputFileName,
    mtProgress, -1, -1);
  fsOriginalFileName := psInputFileName;
  try
    lbPreserveFileFormat := FormatSettings.FileSettings.PreserveFileFormat;
    lePreviousReturns := FormatSettings.Returns.ReturnChars;
    try
      if lbPreserveFileFormat then
      begin
        ReadSourceFile(psInputFileName, lsSourceCode, leContentType, leSourceReturns);
        FormatSettings.Returns.ReturnChars := leSourceReturns;
      end
      else
        ReadTextFile(psInputFileName, lsSourceCode, leContentType);
      fcConverter.FileName := psInputFileName;
      fcConverter.InputCode := lsSourceCode;
      fcConverter.GuiMessages := GuiMessages;
      fcConverter.Convert;
    finally
      FormatSettings.Returns.ReturnChars := lePreviousReturns;
    end;

    if fcConverter.ConvertError then
    begin
      fbFileError := True;
      Exit;
    end;

    lsOut := GetOutputFileName(psInputFileName, psOutputFileName, BackupMode);
    if BackupMode = cmSeparateOutput then
      fsOutFileName := lsOut
    else
      fsOutFileName := psInputFileName;

    // Stage the complete output beside its destination before replacing anything.
    if (BackupMode = cmSeparateOutput) or (lsSourceCode <> fcConverter.OutputCode) then
    begin
      if (BackupMode <> cmInPlace) and (lsOut = '') then
        raise Exception.Create('No output/backup file specified');
      lsTemp := StagingFileName(fsOutFileName);
      try
        if lbPreserveFileFormat then
          WriteSourceFile(lsTemp, fcConverter.OutputCode, leContentType)
        else
          WriteTextFile(lsTemp, fcConverter.OutputCode, leContentType);
        if BackupMode = cmInPlaceWithBackup then
          WriteBackup(lsOut);
        ReplaceOutput(lsTemp, fsOutFileName, fsOutFileName);
      finally
        if FileExists(lsTemp) then
          DeleteFile(lsTemp);
      end;
    end;
    Inc(fiConvertCount);
  except
    on E: Exception do
    begin
      fbFileError := True;
      SendStatusMessage(psInputFileName, E.Message, mtException, -1, -1);
    end;
  end;
end;

procedure TFileConverter.ProcessDirectory(const psDir: string);
var
  lsMessage: string;
  lsNames:   TStringList;
  lsDir:     string;
  liLoop:    integer;
begin
  if not DirectoryExists(psDir) then
  begin
    SendStatusMessage('', 'The directory ' + psDir + ' does not exist',
      mtInputError, -1, -1);
    exit;
  end;

  lsDir := IncludeTrailingPathDelimiter(psDir);

  lsMessage := 'Processing directory ' + lsDir;
  //if Settings.Log.LogLevel in [eLogFiles, eLogTokens] then
  WriteLn(ErrOutput, lsMessage);
  SendStatusMessage('', lsMessage, mtProgress, -1, -1);

  lsNames := TStringList.Create;
  try { finally free }
    GetFileNames(lsDir, lsNames);

    for liLoop := 0 to lsNames.Count - 1 do
    begin
      ProcessFile(lsDir + lsNames[liLoop], '');
      if fbAbort then
        break;
    end;

    { all subdirs }
    if SourceMode = fmDirectoryRecursive then
    begin
      lsNames.Clear;
      GetDirNames(lsDir, lsNames);

      for liLoop := 0 to lsNames.Count - 1 do
      begin
        ProcessDirectory(lsDir + lsNames[liLoop]);
        if fbAbort then
          break;
      end;
    end;

  finally
    lsNames.Free;
  end;
end;

procedure TFileConverter.GetFileNames(const psDir: string; psFiles: TStrings);
var
  rSearch: TSearchRec;
  lsName, lsExt, lsSearch: string;
  bDone:   boolean;
begin
  Assert(psDir <> '');
  Assert(psFiles <> nil);

  { for all pas files in the dir }
  {$IFDEF FPC}
  lsSearch := psDir + AllFilesMask;
  {$ELSE}
  lsSearch := psDir + '*.*';
  {$ENDIF}
  FillChar(rSearch{%H-}, Sizeof(TSearchRec), 0);
  bDone := (FindFirst(lsSearch, 0, rSearch) <> 0);

  while not bDone do
  begin
    lsName := rSearch.Name;
    Assert(lsName <> '');
    if (rSearch.Attr and faDirectory > 0) then
      continue;

    lsExt := ExtractFileExt(lsName);
    if FormatSettings.Clarify.ExtensionIsFormatted(lsExt) then
      psFiles.Add(lsName);

    bDone := (FindNext(rSearch) <> 0);
    Assert(bDone or (rSearch.Name <> lsName));
  end;
  FindClose(rSearch);
end;

procedure TFileConverter.GetDirNames(const psDir: string; psFiles: TStrings);
var
  rSearch:  TSearchRec;
  lsSearch: string;
  bDone:    boolean;
begin
  Assert(psDir <> '');
  Assert(psFiles <> nil);

  {$IFDEF FPC}
  lsSearch := psDir + AllFilesMask;
  {$ELSE}
  lsSearch := psDir + '*.*';
  {$ENDIF}

  FillChar(rSearch{%H-}, Sizeof(TSearchRec), 0);
  bDone := (FindFirst(lsSearch, faDirectory, rSearch) <> 0);

  while not bDone do
  begin
    if (rSearch.Attr and faDirectory > 0) and
      (rSearch.Name <> '.') and (rSearch.Name <> '..') then
      psFiles.Add(rSearch.Name);

    bDone := (FindNext(rSearch) <> 0);
  end;
  FindClose(rSearch);
end;


procedure TFileConverter.Convert;
begin
  fbAbort := False;
  fbFileError := False;
  fiConvertCount := 0;

  { all processors must check thier inclusion settings
    as this may have changed from the UI }

  { process file(s) }
  case SourceMode of
  fmSingleFile:
    ProcessFile(Input, Output);
  fmDirectory, fmDirectoryRecursive:
    ProcessDirectory(Input)
  else
    raise Exception.Create('TConverter.Convert: Bad file recurse type');
  end;

  FinalSummary;
end;

function TFileConverter.OriginalFileName: string;
begin
  Result := fsOriginalFileName;
end;


procedure TFileConverter.FinalSummary;
var
  lsMessage: string;
begin
  if fiConvertCount = 0 then
  begin
    if ConvertError then
      lsMessage := 'Aborted due to error'
    else
      lsMessage := 'Nothing done';
  end
  else if fbAbort then
    lsMessage := 'Aborted after ' + DescribeFileCount(fiConvertCount)
  else if fiConvertCount > 1 then
    lsMessage := 'Finished processing ' + DescribeFileCount(fiConvertCount)
  else
    lsMessage := '';

  if lsMessage <> '' then
  begin
    SendStatusMessage('', lsMessage, mtProgress, -1, -1);

    WriteLn(ErrOutput);
    WriteLn(ErrOutput, lsMessage);
  end;
end;

procedure TFileConverter.Clear;
begin
  fcConverter.Clear;
end;


function TFileConverter.ConvertError: Boolean;
begin
  Result := fbFileError;
end;


function TFileConverter.TokenCount: integer;
begin
  Result := fcConverter.TokenCount;
end;

function TFileConverter.GetOnStatusMessage: TStatusMessageProc;
begin
  Result := fOnStatusMessage;
end;

procedure TFileConverter.SetOnStatusMessage(const Value: TStatusMessageProc);
begin
  fOnStatusMessage := Value;
end;

procedure TFileConverter.SendStatusMessage(const psUnit, psMessage: string;
  const peMessageType: TStatusMessageType;
  const piY, piX: integer);
var
  lsUnit: string;
begin
  if Assigned(fOnStatusMessage) then
  begin
    lsUnit := psUnit;
    if lsUnit = '' then
      lsUnit := OriginalFileName;

    fOnStatusMessage(lsUnit, psMessage, peMessageType, piY, piX);
  end;
end;

end.
