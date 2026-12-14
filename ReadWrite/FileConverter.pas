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
    function HasFormattingDrift: Boolean;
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
  {$IFDEF UNIX}BaseUnix, Unix,{$ENDIF}
  SysUtils,
  { local }
  JcfStringUtils, JcfSystemUtils,
  JcfMiscFunctions, JcfSettings, JcfUnicodeFiles, SetClarify, SettingsTypes;

type
{$IFDEF MSWINDOWS}
  TFileStamp = record
    Exists: Boolean;
    Info: TByHandleFileInformation;
  end;

  PStageRenameInfo = ^TStageRenameInfo;
  TStageRenameInfo = record
    ReplaceExisting: DWORD;
    RootDirectory: THandle;
    FileNameLength: DWORD;
    FileName: array[0..0] of WideChar;
  end;
{$ELSE}
  TFileStamp = record
    Exists: Boolean;
    Info: Stat;
  end;
{$ENDIF}

  TStagedFile = class
  private
    FHandle: THandle;
    FOwnsHandle, FPublished: Boolean;
    FPath: string;
    FStream: THandleStream;
    {$IFDEF UNIX}
    function StillOwnsPath: Boolean;
    {$ENDIF}
  public
    constructor Create(const Target: string);
    destructor Destroy; override;
    procedure Prepare(const Source: TFileStamp);
    procedure Publish(const Target: string);
    property Stream: THandleStream read FStream;
  end;

{$IFDEF MSWINDOWS}
function SetStageInformation(FileHandle: THandle; InfoClass: Integer;
  Info: Pointer; InfoLength: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'SetFileInformationByHandle';

const
  StageDeleteAccess = $00010000;
  StageOpenReparsePoint = $00200000;
  StageRenameInfo = 3;
  StageDispositionInfo = 4;
{$ELSE}
function SetStageMode(FileHandle: LongInt; Mode: LongWord): LongInt; cdecl;
  external 'c' name 'fchmod';
{$ENDIF}

function FileStamp(const Path: string; const AllowLink: Boolean = False;
  const RequireRegular: Boolean = True): TFileStamp;
{$IFDEF MSWINDOWS}
var
  Handle: THandle;
  Flags, ErrorCode: DWORD;
{$ENDIF}
begin
  Result.Exists := False;
{$IFDEF MSWINDOWS}
  Flags := FILE_FLAG_BACKUP_SEMANTICS;
  if not AllowLink then
    Flags := Flags or StageOpenReparsePoint;
  Handle := CreateFileW(PWideChar(UnicodeString(Path)), FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_EXISTING, Flags, 0);
  if Handle = INVALID_HANDLE_VALUE then
  begin
    ErrorCode := GetLastError;
    if (ErrorCode <> ERROR_FILE_NOT_FOUND) and (ErrorCode <> ERROR_PATH_NOT_FOUND) then
      RaiseLastOSError(ErrorCode);
    Exit;
  end;
  try
    if not GetFileInformationByHandle(Handle, Result.Info) then
      RaiseLastOSError;
    if RequireRegular and ((Result.Info.dwFileAttributes and
      (FILE_ATTRIBUTE_DIRECTORY or FILE_ATTRIBUTE_REPARSE_POINT)) <> 0) then
      raise Exception.Create('Output is not a regular file: ' + Path);
  finally
    CloseHandle(Handle);
  end;
{$ELSE}
  if AllowLink then
    Result.Exists := fpStat(PChar(Path), Result.Info) = 0
  else
    Result.Exists := fpLStat(PChar(Path), Result.Info) = 0;
  if not Result.Exists then
  begin
    if (fpgeterrno <> ESysENOENT) and (fpgeterrno <> ESysENOTDIR) then
      RaiseLastOSError;
    Exit;
  end;
  if RequireRegular and not fpS_ISREG(Result.Info.st_mode) then
    raise Exception.Create('Output is not a regular file: ' + Path);
{$ENDIF}
  Result.Exists := True;
end;

procedure RequireUnchanged(const Path: string; const Expected: TFileStamp;
  const AllowLink: Boolean = False);
var
  Current: TFileStamp;
  Same: Boolean;
begin
  Current := FileStamp(Path, AllowLink);
  Same := Expected.Exists = Current.Exists;
  if Same and Expected.Exists then
{$IFDEF MSWINDOWS}
    Same := (Expected.Info.dwVolumeSerialNumber = Current.Info.dwVolumeSerialNumber) and
      (Expected.Info.nFileIndexHigh = Current.Info.nFileIndexHigh) and
      (Expected.Info.nFileIndexLow = Current.Info.nFileIndexLow) and
      (Expected.Info.nFileSizeHigh = Current.Info.nFileSizeHigh) and
      (Expected.Info.nFileSizeLow = Current.Info.nFileSizeLow) and
      (Expected.Info.ftLastWriteTime.dwHighDateTime = Current.Info.ftLastWriteTime.dwHighDateTime) and
      (Expected.Info.ftLastWriteTime.dwLowDateTime = Current.Info.ftLastWriteTime.dwLowDateTime) and
      (Expected.Info.dwFileAttributes = Current.Info.dwFileAttributes)
{$ELSE}
    Same := (Expected.Info.st_dev = Current.Info.st_dev) and
      (Expected.Info.st_ino = Current.Info.st_ino) and
      (Expected.Info.st_size = Current.Info.st_size) and
      (Expected.Info.st_mtime = Current.Info.st_mtime) and
      (Expected.Info.st_mtime_nsec = Current.Info.st_mtime_nsec) and
      (Expected.Info.st_ctime = Current.Info.st_ctime) and
      (Expected.Info.st_ctime_nsec = Current.Info.st_ctime_nsec)
{$ENDIF}
    ;
  if not Same then
    raise Exception.Create('File changed during formatting: ' + Path);
end;

function ReadInputBytes(const Path: string): RawByteString;
var
  Input: TFileStream;
begin
  Input := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    if Input.Size > MaxInt then
      raise Exception.Create('Source file is too large');
    SetLength(Result, Input.Size);
    if Length(Result) <> 0 then
      Input.ReadBuffer(Result[1], Length(Result));
  finally
    Input.Free;
  end;
end;

constructor TStagedFile.Create(const Target: string);
var
  ID: TGUID;
  Attempt: Integer;
  Directory: string;
  ErrorCode: Integer;
begin
  inherited Create;
  Directory := ExtractFilePath(ExpandFileName(Target));
  for Attempt := 1 to 16 do
  begin
    if CreateGUID(ID) <> 0 then
      raise Exception.Create('Cannot allocate a staging file identifier');
    FPath := Directory + '.jcf-' + GUIDToString(ID) + '.tmp';
{$IFDEF MSWINDOWS}
    // Deny other handles. Publish and cancel by handle; never reopen the path.
    FHandle := CreateFileW(PWideChar(UnicodeString(FPath)), GENERIC_WRITE or StageDeleteAccess,
      0, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
    FOwnsHandle := FHandle <> INVALID_HANDLE_VALUE;
    ErrorCode := GetLastError;
    if not FOwnsHandle and (ErrorCode <> ERROR_FILE_EXISTS) and
      (ErrorCode <> ERROR_ALREADY_EXISTS) then
      RaiseLastOSError(ErrorCode);
{$ELSE}
    FHandle := fpOpen(PChar(FPath), O_WRONLY or O_CREAT or O_EXCL, &600);
    FOwnsHandle := FHandle <> THandle(-1);
    ErrorCode := fpgeterrno;
    if not FOwnsHandle and (ErrorCode <> ESysEEXIST) then
      RaiseLastOSError(ErrorCode);
{$ENDIF}
    if FOwnsHandle then
    begin
      FStream := THandleStream.Create(FHandle);
      Exit;
    end;
  end;
  raise Exception.Create('Cannot create an exclusive staging file beside ' + Target);
end;

{$IFDEF UNIX}
function TStagedFile.StillOwnsPath: Boolean;
var
  Opened, Listed: Stat;
begin
  Result := (fpFStat(FHandle, Opened) = 0) and (fpLStat(PChar(FPath), Listed) = 0) and
    (Opened.st_dev = Listed.st_dev) and (Opened.st_ino = Listed.st_ino);
end;
{$ENDIF}

destructor TStagedFile.Destroy;
{$IFDEF MSWINDOWS}
var
  RemoveOnClose: Byte;
{$ENDIF}
begin
  FStream.Free; // THandleStream does not close a caller-owned handle.
  if FOwnsHandle then
  begin
{$IFDEF MSWINDOWS}
    if not FPublished then
    begin
      RemoveOnClose := 1;
      SetStageInformation(FHandle, StageDispositionInfo, @RemoveOnClose, SizeOf(RemoveOnClose));
    end;
    CloseHandle(FHandle);
{$ELSE}
    if not FPublished and StillOwnsPath then
      fpUnlink(PChar(FPath));
    fpClose(FHandle);
{$ENDIF}
  end;
  inherited;
end;

procedure TStagedFile.Prepare(const Source: TFileStamp);
begin
  if FStream.Size = 0 then
    raise Exception.Create('An empty file cannot be published');
{$IFDEF MSWINDOWS}
  if not FlushFileBuffers(FHandle) then
    RaiseLastOSError;
{$ELSE}
  if not StillOwnsPath then
    raise Exception.Create('Staging file path changed during formatting');
  if SetStageMode(FHandle, Source.Info.st_mode and &777) <> 0 then
    raise Exception.Create('Cannot apply Unix permission bits to staging file: ' + FPath);
  if fpFsync(FHandle) <> 0 then
    RaiseLastOSError;
{$ENDIF}
end;

procedure TStagedFile.Publish(const Target: string);
{$IFDEF MSWINDOWS}
var
  Name: UnicodeString;
  Info: PStageRenameInfo;
  BufferSize: DWORD;
{$ENDIF}
begin
{$IFDEF MSWINDOWS}
  Name := UnicodeString(ExpandFileName(Target));
  GetMem(Info, SizeOf(TStageRenameInfo) + Length(Name) * SizeOf(WideChar));
  try
    Info^.ReplaceExisting := 1;
    Info^.RootDirectory := 0;
    Info^.FileNameLength := Length(Name) * SizeOf(WideChar);
    // The Win32 wrapper expects a terminated name as well as its byte length.
    Move(PWideChar(Name)^, Info^.FileName[0], Info^.FileNameLength + SizeOf(WideChar));
    BufferSize := PtrUInt(@Info^.FileName) - PtrUInt(Info) + Info^.FileNameLength + SizeOf(WideChar);
    if not SetStageInformation(FHandle, StageRenameInfo, Info, BufferSize) then
      RaiseLastOSError;
  finally
    FreeMem(Info);
  end;
{$ELSE}
  if not StillOwnsPath then
    raise Exception.Create('Staging file path changed before replacement');
  if fpRename(PChar(FPath), PChar(Target)) <> 0 then
    RaiseLastOSError;
{$ENDIF}
  FPublished := True;
end;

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
  if not (BackupMode in [cmSeparateOutput, cmCheck]) and FileIsReadOnly(psInputFileName) then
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

var
  lsOut, lsSourceCode, FormattedCode: string;
  Original: RawByteString;
  SourceStamp, DestinationStamp, BackupStamp: TFileStamp;
  Staged, StagedBackup: TStagedFile;
  LegacyInput: TMemoryStream;
  lbPreserveFileFormat, lbPreserveLineBreaks, lbChanged: Boolean;
  leContentType: TFileContentType;
  leSourceReturns, lePreviousReturns: TReturnChars;
  CheckOutput: TMemoryStream;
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
    lsOut := '';
    if BackupMode <> cmCheck then
    begin
      lsOut := GetOutputFileName(psInputFileName, psOutputFileName, BackupMode);
      if BackupMode = cmSeparateOutput then
      begin
        fsOutFileName := lsOut;
        DestinationStamp := FileStamp(lsOut);
      end
      else
      begin
        fsOutFileName := psInputFileName;
        if BackupMode = cmInPlaceWithBackup then
          BackupStamp := FileStamp(lsOut, False, False);
      end;
    end;
    SourceStamp := FileStamp(psInputFileName, BackupMode in [cmCheck, cmSeparateOutput]);
    Original := ReadInputBytes(psInputFileName);
    RequireUnchanged(psInputFileName, SourceStamp, BackupMode in [cmCheck, cmSeparateOutput]);
    lbPreserveFileFormat := FormatSettings.FileSettings.PreserveFileFormat;
    lbPreserveLineBreaks := lbPreserveFileFormat and FormatSettings.Returns.PreserveLineBreaks and
      not FormatSettings.Obfuscate.Enabled and (FormatSettings.Clarify.OnceOffs <> eRunOnly);
    lePreviousReturns := FormatSettings.Returns.ReturnChars;
    try
      if lbPreserveFileFormat then
      begin
        DecodeSourceBytes(Original, lbPreserveLineBreaks, lsSourceCode, leContentType, leSourceReturns);
        FormatSettings.Returns.ReturnChars := leSourceReturns;
        if leContentType = eUtf8 then
          fcConverter.SetSourceEncoding(Utf8CodePage, False)
        else
          fcConverter.SetSourceEncoding(FormatSettings.FileSettings.BomlessCodePage, True);
      end
      else
      begin
        LegacyInput := TMemoryStream.Create;
        try
          if Length(Original) <> 0 then
            LegacyInput.WriteBuffer(Original[1], Length(Original));
          LegacyInput.Position := 0;
          ReadTextStream(LegacyInput, lsSourceCode, leContentType);
        finally
          LegacyInput.Free;
        end;
        fcConverter.SetSourceEncoding(0, False);
      end;
      fcConverter.FileName := psInputFileName;
      fcConverter.InputCode := lsSourceCode;
      fcConverter.GuiMessages := GuiMessages;
      fcConverter.Convert;
      FormattedCode := fcConverter.OutputCode;
      if lbPreserveLineBreaks and not fcConverter.ConvertError and (lsSourceCode <> FormattedCode) then
      begin
        if not SameSourceLineEndings(lsSourceCode, FormattedCode) then
          raise Exception.Create('Formatting changed the source line-ending sequence');
        fcConverter.InputCode := FormattedCode;
        fcConverter.GuiMessages := False;
        fcConverter.OnStatusMessage := nil;
        try
          fcConverter.Convert;
        finally
          fcConverter.OnStatusMessage := SendStatusMessage;
        end;
        if fcConverter.ConvertError then
          raise Exception.Create('Formatted output failed syntax validation');
        if fcConverter.OutputCode <> FormattedCode then
          raise Exception.Create('Formatted output is not idempotent');
      end;
    finally
      FormatSettings.Returns.ReturnChars := lePreviousReturns;
    end;

    if fcConverter.ConvertError then
    begin
      Inc(fiFailedCount);
      Exit;
    end;

    lbChanged := lsSourceCode <> FormattedCode;
    if BackupMode = cmCheck then
    begin
      if lbChanged then
      begin
        // Exercise the writer without opening an output path or creating a staging file.
        CheckOutput := TMemoryStream.Create;
        try
          if lbPreserveFileFormat then
            WriteSourceToStream(CheckOutput, FormattedCode, leContentType)
          else
            WriteTextToStream(CheckOutput, FormattedCode, leContentType);
        finally
          CheckOutput.Free;
        end;
        Inc(fiFormattedCount);
        SendStatusMessage(psInputFileName, 'Would format', mtProgress, -1, -1);
      end
      else
        Inc(fiUnchangedCount);
      Exit;
    end;

    if (BackupMode = cmSeparateOutput) or lbChanged then
    begin
      if (BackupMode <> cmInPlace) and (lsOut = '') then
        raise Exception.Create('No output/backup file specified');
      Staged := TStagedFile.Create(fsOutFileName);
      try
        if lbPreserveFileFormat then
          WriteSourceToStream(Staged.Stream, FormattedCode, leContentType)
        else
          WriteTextToStream(Staged.Stream, FormattedCode, leContentType);
        Staged.Prepare(SourceStamp);

        // The exact source snapshot being formatted is also the backup payload.
        RequireUnchanged(psInputFileName, SourceStamp, BackupMode = cmSeparateOutput);
        if ReadInputBytes(psInputFileName) <> Original then
          raise Exception.Create('Source bytes changed during formatting: ' + psInputFileName);
        if BackupMode = cmInPlaceWithBackup then
        begin
          StagedBackup := TStagedFile.Create(lsOut);
          try
            if Length(Original) <> 0 then
              StagedBackup.Stream.WriteBuffer(Original[1], Length(Original));
            StagedBackup.Prepare(SourceStamp);
            RequireUnchanged(psInputFileName, SourceStamp);
            RequireUnchanged(lsOut, BackupStamp);
            StagedBackup.Publish(lsOut);
          finally
            StagedBackup.Free;
          end;
        end;
        RequireUnchanged(psInputFileName, SourceStamp, BackupMode = cmSeparateOutput);
        if BackupMode = cmSeparateOutput then
          RequireUnchanged(lsOut, DestinationStamp);
        Staged.Publish(fsOutFileName);
      finally
        Staged.Free;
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

    if BackupMode = cmCheck then
    begin
      lsFiles.Sort;
      lsDirectories.Sort;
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
  if BackupMode = cmCheck then
    lsMessage := Format('Files: %d would format, %d unchanged, %d skipped, %d failed',
      [fiFormattedCount, fiUnchangedCount, fiSkippedCount, fiFailedCount])
  else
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


function TFileConverter.HasFormattingDrift: Boolean;
begin
  Result := fiFormattedCount > 0;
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
