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
    fiFormattedCount, fiUnchangedCount, fiSkippedCount, fiFailedCount: Integer;
    fiDirectoryErrors: Integer;

    procedure SendStatusMessage(const psUnit, psMessage: string;
      const peMessageType: TStatusMessageType;
      const piY, piX: integer);

    procedure GetDirectoryEntries(const psDir: string; psFiles, psDirectories: TStrings);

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
  JcfMiscFunctions, JcfSettings, JcfUnicodeFiles, SetClarify, SettingsTypes;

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

  { all kinds of chaos ensues if you work with readonly files,
    for e.g. you can rename them to .bak, but on the next run you will be unable to delete the old .bak files.
    They are only safe when the source is read not written, ie "output to separate file" backup mode
  }
  if (BackupMode <> cmSeparateOutput) and (FileIsReadOnly(psInputFileName)) then
  begin
    SendStatusMessage(psInputFileName, 'The file is read-only', mtInputError, -1, -1);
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
  lbPreserveFileFormat, lbPreserveLineBreaks, lbChanged: Boolean;
  leContentType: TFileContentType;
  leSourceReturns, lePreviousReturns: TReturnChars;
begin
  fsOriginalFileName := psInputFileName;
  fsOutFileName := '';
  try
    if not PreProcessChecks(psInputFileName) then
    begin
      Inc(fiFailedCount);
      Exit;
    end;

    SendStatusMessage(psInputFileName, 'Formatting file ' + psInputFileName,
      mtProgress, -1, -1);
    lbPreserveFileFormat := FormatSettings.FileSettings.PreserveFileFormat;
    lbPreserveLineBreaks := lbPreserveFileFormat and FormatSettings.Returns.PreserveLineBreaks and
      not FormatSettings.Obfuscate.Enabled and (FormatSettings.Clarify.OnceOffs <> eRunOnly);
    lePreviousReturns := FormatSettings.Returns.ReturnChars;
    try
      if lbPreserveFileFormat then
      begin
        ReadSourceFile(psInputFileName, lbPreserveLineBreaks, lsSourceCode, leContentType, leSourceReturns);
        FormatSettings.Returns.ReturnChars := leSourceReturns;
        if leContentType = eUtf8 then
          fcConverter.SetSourceEncoding(Utf8CodePage, False)
        else
          fcConverter.SetSourceEncoding(FormatSettings.FileSettings.BomlessCodePage, True);
      end
      else
      begin
        ReadTextFile(psInputFileName, lsSourceCode, leContentType);
        fcConverter.SetSourceEncoding(0, False);
      end;
      fcConverter.FileName := psInputFileName;
      fcConverter.InputCode := lsSourceCode;
      fcConverter.GuiMessages := GuiMessages;
      fcConverter.Convert;
    finally
      FormatSettings.Returns.ReturnChars := lePreviousReturns;
    end;

    if fcConverter.ConvertError then
    begin
      Inc(fiFailedCount);
      Exit;
    end;

    if lbPreserveLineBreaks and not SameSourceLineEndings(lsSourceCode, fcConverter.OutputCode) then
      raise Exception.Create('Formatting changed the source line-ending sequence');

    lsOut := GetOutputFileName(psInputFileName, psOutputFileName, BackupMode);
    if BackupMode = cmSeparateOutput then
      fsOutFileName := lsOut
    else
      fsOutFileName := psInputFileName;

    // Stage the complete output beside its destination before replacing anything.
    lbChanged := lsSourceCode <> fcConverter.OutputCode;
    if (BackupMode = cmSeparateOutput) or lbChanged then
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
    if lbChanged then
      Inc(fiFormattedCount)
    else
      Inc(fiUnchangedCount);
  except
    on E: Exception do
    begin
      Inc(fiFailedCount);
      SendStatusMessage(psInputFileName, E.Message, mtException, -1, -1);
    end;
  end;
end;

procedure TFileConverter.ProcessDirectory(const psDir: string);
var
  lsFiles, lsDirectories: TStringList;
  lsDir: string;
  I: Integer;
begin
  lsDir := IncludeTrailingPathDelimiter(psDir);
  SendStatusMessage(psDir, 'Processing directory', mtProgress, -1, -1);

  lsFiles := TStringList.Create;
  lsDirectories := TStringList.Create;
  try
    try
      if not DirectoryExists(psDir) then
        raise Exception.Create('Directory does not exist');
      {$IFDEF UNIX}
      if fpAccess(PChar(psDir), R_OK or X_OK) <> 0 then
        RaiseLastOSError;
      {$ENDIF}
      GetDirectoryEntries(lsDir, lsFiles, lsDirectories);
    except
      on E: Exception do
      begin
        Inc(fiDirectoryErrors);
        SendStatusMessage(psDir, E.Message, mtInputError, -1, -1);
      end;
    end;

    for I := 0 to lsFiles.Count - 1 do
    begin
      if fbAbort then
        Exit;
      ProcessFile(lsDir + lsFiles[I], '');
    end;

    for I := 0 to lsDirectories.Count - 1 do
    begin
      if fbAbort then
        Exit;
      ProcessDirectory(lsDir + lsDirectories[I]);
    end;
  finally
    lsDirectories.Free;
    lsFiles.Free;
  end;
end;

procedure TFileConverter.GetDirectoryEntries(const psDir: string; psFiles, psDirectories: TStrings);
var
  Search: TSearchRec;
  Status: Integer;
  Name, Ext, Suffix: string;
  SpecialEntry: Boolean;
  {$IFDEF UNIX}
  Info: Stat;
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  Attributes: DWORD;
  {$ENDIF}
begin
  Status := SysUtils.FindFirst(psDir + '*', faAnyFile, Search);
  if Status <> 0 then
  begin
    {$IFDEF MSWINDOWS}
    if (Status <> ERROR_FILE_NOT_FOUND) and (Status <> ERROR_NO_MORE_FILES) then
      raise EOSError.Create(SysErrorMessage(Status));
    {$ENDIF}
    Exit;
  end;

  try
    repeat
      Name := Search.Name;
      if (Name <> '.') and (Name <> '..') then
      begin
        try
          SpecialEntry := False;
          {$IFDEF UNIX}
          // FindFirst can report a directory link as a directory on FPC.
          if fpLStat(PChar(psDir + Name), Info) <> 0 then
            RaiseLastOSError;
          SpecialEntry := not (fpS_ISREG(Info.st_mode) or fpS_ISDIR(Info.st_mode));
          {$ENDIF}
          {$IFDEF MSWINDOWS}
          Attributes := Windows.GetFileAttributes(PChar(psDir + Name));
          if Attributes = INVALID_FILE_ATTRIBUTES then
            RaiseLastOSError;
          SpecialEntry := (Attributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
          {$ENDIF}
          if SpecialEntry or ((Search.Attr and (faHidden or faSysFile)) <> 0) then
            Inc(fiSkippedCount)
          else if (Search.Attr and faDirectory) <> 0 then
          begin
            if SourceMode = fmDirectoryRecursive then
              psDirectories.Add(Name);
          end
          else
          begin
            Ext := ExtractFileExt(Name);
            Suffix := ExtractFileExt(ChangeFileExt(Name, ''));
            // Batch output and backup files must not be processed as sources.
            if FormatSettings.Clarify.ExtensionIsFormatted(Ext) and
              not (SameText(Suffix, '.bak') or SameText(Suffix, '.fmt')) then
              psFiles.Add(Name)
            else
              Inc(fiSkippedCount);
          end;
        except
          on E: Exception do
          begin
            Inc(fiFailedCount);
            SendStatusMessage(psDir + Name, E.Message, mtInputError, -1, -1);
          end;
        end;
      end;
      Status := SysUtils.FindNext(Search);
    until Status <> 0;
    {$IFDEF MSWINDOWS}
    if Status <> ERROR_NO_MORE_FILES then
      raise EOSError.Create(SysErrorMessage(Status));
    {$ENDIF}
  finally
    SysUtils.FindClose(Search);
  end;
end;

procedure TFileConverter.Convert;
begin
  fbAbort := False;
  fiFormattedCount := 0;
  fiUnchangedCount := 0;
  fiSkippedCount := 0;
  fiFailedCount := 0;
  fiDirectoryErrors := 0;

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
  lsMessage := Format('Files: %d formatted, %d unchanged, %d skipped, %d failed',
    [fiFormattedCount, fiUnchangedCount, fiSkippedCount, fiFailedCount]);
  if fiDirectoryErrors > 0 then
    lsMessage := lsMessage + Format(' (%d directory errors)', [fiDirectoryErrors]);
  if fbAbort then
    lsMessage := lsMessage + ' (cancelled)';
  SendStatusMessage(Input, lsMessage, mtFinalSummary, -1, -1);
end;

procedure TFileConverter.Clear;
begin
  fcConverter.Clear;
end;


function TFileConverter.ConvertError: Boolean;
begin
  Result := (fiFailedCount > 0) or (fiDirectoryErrors > 0);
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
