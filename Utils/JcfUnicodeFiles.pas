unit JcfUnicodeFiles;

{(*}
(*------------------------------------------------------------------------------
 Delphi Code formatter source code

The Original Code is JcfUnicodeFiles, released March 2007.
The Initial Developer of the Original Code is Anthony Steele. 
Portions created by Anthony Steele are Copyright (C) 2007 Anthony Steele.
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

uses Classes, SettingsTypes;

type
  TFileContentType = (eUnknown, e8Bit, eUtf8,
    eUtf16LittleEndian, eUtf16BigEndian,
    eUtf32LittleEndian, eUtf32BigEndian);

function TypeOfTextFile(const psFileName: string): TFileContentType;

procedure ReadTextFile(const psFileName: string; out psContents: String;
  out peContentType: TFileContentType);

procedure WriteTextFile(const psFileName: string; const psContents: String;
  const peContentType: TFileContentType);

{ Preserve bytes in ASCII-compatible source, including BOM-less files whose
  encoding cannot be inferred. }
procedure ReadSourceFile(const psFileName: string; const pbPreserveLineBreaks: Boolean; out psContents: string;
  out peContentType: TFileContentType; out peReturns: TReturnChars);
procedure WriteSourceFile(const psFileName, psContents: string;
  const peContentType: TFileContentType);
procedure DecodeSourceBytes(const Bytes: RawByteString; const pbPreserveLineBreaks: Boolean;
  out psContents: string; out peContentType: TFileContentType; out peReturns: TReturnChars);
procedure ReadTextStream(const Stream: TStream; out psContents: string;
  out peContentType: TFileContentType);
procedure WriteSourceToStream(const Stream: TStream; const psContents: string;
  const peContentType: TFileContentType);
procedure WriteTextToStream(const Stream: TStream; const psContents: string;
  const peContentType: TFileContentType);
function SameSourceLineEndings(const psBefore, psAfter: string): Boolean;


implementation

uses
  { delphi }
  SysUtils, {$IFNDEF FPC}Dialogs, {$ENDIF}JcfStringUtils;

const
  // byte order markers (BOM)
  // these are found at the start of the file

  /// 3 bytes for UTF-8
  Utf8Marker12 = $BBEF;
  Utf8Marker1 = $EF;
  Utf8Marker2 = $BB;
  Utf8Marker3  = $BF;

  // 4 bytes for UTF-16. Big or little-endian
  Utf16LittleEndianMarker = $FEFF;
  Utf16BigEndianMarker = $FFFE;

  // 4 bytes for utf-32. Big or little-endian
  Utf32LittleEndianMarker1 = $FEFF;
  Utf32LittleEndianMarker2 = $0000;

  Utf32BigEndianMarker1 = $0000;
  Utf32BigEndianMarker2 = $FFFE;

  //MaxAnsiChar = 127;

function ReadFileHeader(const pcFileStream: TStream): TFileContentType;
var
  word1: word;
  word2: word;
  byte3: byte;
begin
  // small files are ansi
  if pcFileStream.Size < 4 then
  begin
    Result := e8Bit;
    exit;
  end;

  // read the first 4 bytes
  pcFileStream.Seek(0, soFromBeginning);

  word1:=0;
  word2:=0;
  pcFileStream.Read(word1, SizeOf(word));
  pcFileStream.Read(word2, SizeOf(word));

  byte3 := byte(word2);

  if (word1 = Utf32LittleEndianMarker1) and (word2 = Utf32LittleEndianMarker2) then
  begin
    Result := eUtf32LittleEndian;
  end
  else if (word1 = Utf32BigEndianMarker1) and (word2 = Utf32BigEndianMarker2) then
  begin
    Result := eUtf32BigEndian;
  end
  else if (word1 = Utf8Marker12) and (byte3 = Utf8Marker3) then
  begin
    Result := eUtf8;
  end
  else if (word1 = Utf16LittleEndianMarker) then
  begin
    Result := eUtf16LittleEndian;
  end
  else if (word1 = Utf16BigEndianMarker) then
  begin
    Result := eUtf16BigEndian;
  end
  else
  begin
    Result := e8Bit;
  end;

end;

function TypeOfTextFile(const psFileName: string): TFileContentType;
var
  fs: TFileStream;
begin
  {open file}
  fs := TFileStream.Create(psFileName, fmOpenRead);
  try
    Result := ReadFileHeader(fs);
  finally
    // close the file
    fs.Free;
  end;
end;

procedure ReadPastFileHeader(const pcFileStream: TStream; const peContentType: TFileContentType);
var
  liOffsetBytes: integer;
begin
  case peContentType of
    e8Bit:
      liOffsetBytes := 0;
    eUtf8:
      liOffsetBytes := 3;
    eUtf16LittleEndian, eUtf16BigEndian:
      liOffsetBytes := 2;
    eUtf32LittleEndian, eUtf32BigEndian:
      liOffsetBytes := 4;
    else
      raise Exception.Create('Unknown file content type: ' + IntToStr(Ord(peContentType)));
  end;

  pcFileStream.Seek(liOffsetBytes, soFromBeginning);
end;

{ this is one of the few cases where 'AnsiString' must be used }
function Read8BitFile(const pcFileStream: TStream): String;
var
  liBytesRemaining: integer;
  lsContents8bit: AnsiString;
begin
  liBytesRemaining := pcFileStream.Size - pcFileStream.Position;
  // read the bytes into a string
  SetLength(lsContents8bit, liBytesRemaining);
  if pcFileStream.Size > 0 then
  begin
    pcFileStream.ReadBuffer(lsContents8bit[1], liBytesRemaining);
  end;
  Result := String(lsContents8bit);
end;


function ReadUtf8File(const pcFileStream: TStream): String;
var
  //bomBuf: array[0..2] of Byte;
  liBytesRemaining: integer;
  lsContents: UTF8String;
begin
  liBytesRemaining := pcFileStream.Size - pcFileStream.Position;
  {if liBytesRemaining >= length(bomBuf) then
  begin
    pcFileStream.ReadBuffer(bomBuf[0], length(bomBuf));
    if not ((bomBuf[0] = $ef) and (bomBuf[1] = $bb) and (bomBuf[2] = $bf)) then
      pcFileStream.Seek(0, soFromBeginning);
    liBytesRemaining := pcFileStream.Size - pcFileStream.Position;
  end;}
  SetLength(lsContents, liBytesRemaining);
  pcFileStream.ReadBuffer(lsContents[1], liBytesRemaining);
  Result := String(lsContents);
end;


function Read16BitFile(const pcFileStream: TStream; const pbBigEndian: boolean): WideString;
var
  liBytesRemaining: integer;
  liLoop: integer;
  lsWideContents: WideString;
begin
  // read it
  liBytesRemaining := pcFileStream.Size - pcFileStream.Position;
  SetLength(lsWideContents, liBytesRemaining div 2);
  pcFileStream.Read(lsWideContents[1], liBytesRemaining);

  if pbBigEndian then
  begin
    // swap the bytes
    for liLoop := 1 to Length(lsWideContents) do
      lsWideContents[liLoop] := WideChar(Swap(word(lsWideContents[liLoop])));
  end;

  Result := lsWideContents;
end;

function SwapWords(const value: UCS4Char): UCS4Char;
var
  hi: word;
  lo: word;
begin
  // split into 16-bit words
  hi := value shr 16;
  lo := (value and $0000FFFF); // Prevent Range check error by converting to a word

  hi := Swap(hi);
  lo := Swap(lo);

  // recombine
  Result := (lo shl 16) + hi;
end;

function Read32BitFile(const pcFileStream: TStream; pbBigEndian: boolean): WideString;
var
  liBytesRemaining: integer;
  charsRemaining: integer;
  ucs4Chars: UCS4String;
  liLoop: integer;
begin
  liBytesRemaining := pcFileStream.Size - pcFileStream.Position;
  charsRemaining := liBytesRemaining div 4;

  SetLength(ucs4Chars, charsRemaining);
  pcFileStream.Read(ucs4Chars[0], liBytesRemaining);

  if pbBigEndian then
  begin
    // swap the bytes
    for liLoop := 0 to charsRemaining - 1 do
      ucs4Chars[liLoop] := SwapWords(ucs4Chars[liLoop]);
  end;

  Result := UCS4StringToWideString(ucs4Chars);
end;

{ read in a text file,
  the file can contain 8-bit or 16-bit chars
  code is much adapted from a sample by Mike Shkolnik
  in nntp://borland.public.delphi.rtl.general
  Re: Read UNICODE/ANSI/ASCII Text File to String
  at: Jan 23 2006, 12:17
  found at http://delphi.newswhat.com/geoxml/forumhistorythread?groupname=borland.public.delphi.rtl.general&messageid=43d485bf$1@newsgroups.borland.com
}
procedure ReadTextFile(const psFileName: string; out psContents: String;
  out peContentType: TFileContentType);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(psFileName, fmOpenRead);
  try
    ReadTextStream(fs, psContents, peContentType);
  finally
    fs.Free;
  end;
end;

procedure ReadTextStream(const Stream: TStream; out psContents: string;
  out peContentType: TFileContentType);
begin
  peContentType := ReadFileHeader(Stream);
  ReadPastFileHeader(Stream, peContentType);
  case peContentType of
    e8Bit: psContents := Read8BitFile(Stream);
    eUtf8: psContents := ReadUtf8File(Stream);
    eUtf16LittleEndian, eUtf16BigEndian:
      psContents := {%H-}Read16BitFile(Stream, peContentType = eUtf16BigEndian);
    eUtf32LittleEndian, eUtf32BigEndian:
      psContents := {%H-}Read32BitFile(Stream, peContentType = eUtf32BigEndian);
  else
    raise Exception.Create('Unknown file content type: ' + IntToStr(Ord(peContentType)));
  end;
end;


{ this is one of the few cases when "AnsiString" must be used }
procedure Write8BitFile(const pcFileStream: TStream; const psContents: String);
var
  Len:    integer;
  lsContents: AnsiString;
begin
  lsContents := AnsiString(psContents);
  Len := Length(lsContents);
  if Len > 0 then
    pcFileStream.WriteBuffer(lsContents[1], Len);
end;

{ this is one of the few cases when "AnsiString" must be used }
procedure WriteUtf8File(const pcFileStream: TStream; const psContents: String);
var
  Len:    integer;
  lsContents: UTF8String;
  utf8Header: array [0..2] of byte;
begin
  lsContents := UTF8String(psContents);
  Len := Length(lsContents);
  // write the BOM
  utf8Header[0] := Utf8Marker1;
  utf8Header[1] := Utf8Marker2;
  utf8Header[2] := Utf8Marker3;
  pcFileStream.WriteBuffer(utf8Header[0], 3);

  if Len > 0 then
    pcFileStream.WriteBuffer(lsContents[1], Len);
end;

procedure Write16BitFile(const pcFileStream: TStream;
  const psContents: WideString; const pbBigEndian: boolean);
var
  Len:    integer;
  liLoop: integer;
  wChar:  word;
begin
  Len := Length(psContents);

  if Len > 0 then
  begin
    if pbBigEndian then
    begin
      // write the BOM
      wChar := Utf16BigEndianMarker;
      pcFileStream.WriteBuffer(wChar, 2);

      for liLoop := 1 to Len do
      begin
        wChar := Swap(word(psContents[liLoop]));
        pcFileStream.WriteBuffer(wChar, 2);
      end;
    end
    else
    begin
      // write the BOM
      wChar := Utf16LittleEndianMarker;
      pcFileStream.WriteBuffer(wChar, 2);

      pcFileStream.WriteBuffer(psContents[1], Len * 2);
    end;
  end;
end;

procedure Write32BitFile(const pcFileStream: TStream;
  const psContents: WideString; const pbBigEndian: boolean);
var
  Len:    integer;
  liLoop: integer;
  lsUcs4String: UCS4String;
  lcUcs4Char: UCS4Char;
  wChar: word;
begin
  Len := Length(psContents);

  if Len > 0 then
  begin
    lsUcs4String := WideStringToUCS4String(psContents);

    if pbBigEndian then
    begin
      // write the BOM
      wChar := Utf32BigEndianMarker1;
      pcFileStream.WriteBuffer(wChar, 2);
      wChar := Utf32BigEndianMarker2;
      pcFileStream.WriteBuffer(wChar, 2);

      for liLoop := 0 to Len do
      begin
        lcUcs4Char := SwapWords(lsUcs4String[liLoop]);
        pcFileStream.WriteBuffer(lcUcs4Char, 4);
      end;
    end
    else
    begin
      // write the BOM
      wChar := Utf32LittleEndianMarker1;
      pcFileStream.WriteBuffer(wChar, 2);
      wChar := Utf32LittleEndianMarker2;
      pcFileStream.WriteBuffer(wChar, 2);

      // an array not a real string, indexed from zero
      pcFileStream.WriteBuffer(lsUcs4String[0], (Len + 1) * 4);
    end;
  end;
end;

procedure WriteTextFile(const psFileName: string; const psContents: String;
  const peContentType: TFileContentType);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(psFileName, fmCreate);
  try
    WriteTextToStream(Stream, psContents, peContentType);
  finally
    Stream.Free;
  end;
end;

procedure WriteTextToStream(const Stream: TStream; const psContents: string;
  const peContentType: TFileContentType);
begin
  case peContentType of
    e8Bit:
    begin
      // FIX: always write back as UTF-8
      {Write8BitFile}WriteUtf8File(Stream, psContents);
    end;

    eUtf8:
    begin
      WriteUtf8File(Stream, psContents);
    end;

    eUtf16LittleEndian, eUtf16BigEndian:
    begin
      Write16BitFile(Stream, psContents{%H-}, peContentType = eUtf16BigEndian);
    end;

    eUtf32LittleEndian, eUtf32BigEndian:
    begin
      Write32BitFile(Stream, psContents{%H-}, peContentType = eUtf32BigEndian);
    end;

    else
      raise Exception.Create('Unknown file content type: ' + IntToStr(Ord(peContentType)));

  end;
end;

procedure ReadSourceFile(const psFileName: string; const pbPreserveLineBreaks: Boolean; out psContents: string;
  out peContentType: TFileContentType; out peReturns: TReturnChars);
var
  Stream: TFileStream;
  Bytes: RawByteString;
begin
  Stream := TFileStream.Create(psFileName, fmOpenRead or fmShareDenyWrite);
  try
    if Stream.Size > MaxInt then
      raise Exception.Create('Source file is too large');
    SetLength(Bytes, Stream.Size);
    if Length(Bytes) > 0 then
      Stream.ReadBuffer(Bytes[1], Length(Bytes));
  finally
    Stream.Free;
  end;
  DecodeSourceBytes(Bytes, pbPreserveLineBreaks, psContents, peContentType, peReturns);
end;

procedure DecodeSourceBytes(const Bytes: RawByteString; const pbPreserveLineBreaks: Boolean;
  out psContents: string; out peContentType: TFileContentType; out peReturns: TReturnChars);
var
  I, Offset, ByteCount: Integer;
  LineEnding: TReturnChars;
begin
  ByteCount := Length(Bytes);
  Offset := 0;
  peContentType := e8Bit;
  if (ByteCount >= 3) and (Ord(Bytes[1]) = $EF) and
    (Ord(Bytes[2]) = $BB) and (Ord(Bytes[3]) = $BF) then
  begin
    peContentType := eUtf8;
    Offset := 3;
  end
  else if ((ByteCount >= 2) and
    (((Ord(Bytes[1]) = $FF) and (Ord(Bytes[2]) = $FE)) or
     ((Ord(Bytes[1]) = $FE) and (Ord(Bytes[2]) = $FF)))) or
    ((ByteCount >= 4) and (Bytes[1] = #0) and (Bytes[2] = #0) and
     (Ord(Bytes[3]) = $FE) and (Ord(Bytes[4]) = $FF)) then
    raise Exception.Create('UTF-16 and UTF-32 source are unsupported in PreserveFileFormat');

  { Project each byte onto one lexer character, including on Unicode Delphi. }
  SetLength(psContents, ByteCount - Offset);
  {$IFDEF UNICODE}
  for I := 1 to Length(psContents) do
    psContents[I] := Char(Ord(Bytes[I + Offset]));
  {$ELSE}
  if Length(psContents) > 0 then
    Move(Bytes[Offset + 1], psContents[1], Length(psContents));
  {$ENDIF}

  if (peContentType = eUtf8) and not IsValidUtf8(psContents) then
    raise Exception.Create('Invalid UTF-8 after UTF-8 BOM');
  if Pos(#0, psContents) > 0 then
    raise Exception.Create('NUL byte in source file');

  peReturns := rcLeaveAsIs;
  if pbPreserveLineBreaks then
    Exit;

  I := 1;
  while I <= Length(psContents) do
  begin
    case psContents[I] of
      #10: LineEnding := rcLinefeed;
      #13:
        begin
          if (I = Length(psContents)) or (psContents[I + 1] <> #10) then
            raise Exception.Create('Unsupported CR line ending in source file');
          LineEnding := rcCrLf;
          Inc(I);
        end;
    else
      LineEnding := rcLeaveAsIs;
    end;
    if LineEnding <> rcLeaveAsIs then
    begin
      if (peReturns <> rcLeaveAsIs) and (peReturns <> LineEnding) then
        raise Exception.Create('Mixed line endings in source file');
      peReturns := LineEnding;
    end;
    Inc(I);
  end;
  if peReturns = rcLeaveAsIs then
    peReturns := rcPlatform;
end;

function SameSourceLineEndings(const psBefore, psAfter: string): Boolean;
var
  BeforeIndex, AfterIndex, BeforeWidth, AfterWidth: Integer;

  function NextLineBreak(const Text: string; var Index: Integer): Integer;
  begin
    while (Index <= Length(Text)) and not CharIsReturn(Text[Index]) do
      Inc(Index);
    Result := SourceLineBreakWidth(Text, Index);
  end;

begin
  BeforeIndex := 1;
  AfterIndex := 1;
  repeat
    BeforeWidth := NextLineBreak(psBefore, BeforeIndex);
    AfterWidth := NextLineBreak(psAfter, AfterIndex);
    if BeforeWidth <> AfterWidth then
      Exit(False);
    if BeforeWidth = 0 then
      Exit(True);
    if psBefore[BeforeIndex] <> psAfter[AfterIndex] then
      Exit(False);
    Inc(BeforeIndex, BeforeWidth);
    Inc(AfterIndex, AfterWidth);
  until False;
end;

procedure WriteSourceFile(const psFileName, psContents: string;
  const peContentType: TFileContentType);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(psFileName, fmCreate);
  try
    WriteSourceToStream(Stream, psContents, peContentType);
  finally
    Stream.Free;
  end;
end;

procedure WriteSourceToStream(const Stream: TStream; const psContents: string;
  const peContentType: TFileContentType);
const
  Utf8Bom: array[0..2] of Byte = ($EF, $BB, $BF);
{$IFDEF UNICODE}
var
  Bytes: AnsiString;
  I: Integer;
  {$ENDIF}
begin
  if (peContentType = eUtf8) and not IsValidUtf8(psContents) then
    raise Exception.Create('Formatting produced invalid UTF-8');

  if peContentType = eUtf8 then
    Stream.WriteBuffer(Utf8Bom, SizeOf(Utf8Bom));
  {$IFDEF UNICODE}
  SetLength(Bytes, Length(psContents));
  for I := 1 to Length(psContents) do
  begin
    if Ord(psContents[I]) > 255 then
      raise Exception.Create('Formatting produced characters outside the source byte range');
    Bytes[I] := AnsiChar(Ord(psContents[I]));
  end;
  if Length(Bytes) > 0 then
    Stream.WriteBuffer(Bytes[1], Length(Bytes));
  {$ELSE}
  if Length(psContents) > 0 then
    Stream.WriteBuffer(psContents[1], Length(psContents));
  {$ENDIF}
end;


end.
