{(*}
(*------------------------------------------------------------------------------
 Delphi Code formatter source code 

The Original Code is SetFile.pas, released April 2000.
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

unit SetFile;

{ settings to do with files
  AFS 29 Dec 1999
}

{$I JcfGlobal.inc}

interface

uses
  { local }
  JcfSetBase, SettingsStream;

type

  TSetFile = class(TSetBase)
  private
    fbPreserveFileFormat: Boolean;
    fiBomlessCodePage: Integer;

  public
    constructor Create;

    procedure WriteToStream(const pcOut: TSettingsOutput); override;
    procedure ReadFromStream(const pcStream: TSettingsInput); override;

    property PreserveFileFormat: Boolean read fbPreserveFileFormat write fbPreserveFileFormat;
    property BomlessCodePage: Integer read fiBomlessCodePage write fiBomlessCodePage;
  end;

implementation

const
  REG_PRESERVE_FILE_FORMAT = 'PreserveFileFormat';
  REG_BOMLESS_CODE_PAGE = 'BomlessCodePage';

constructor TSetFile.Create;
begin
  inherited;
  SetSection('File');
end;

procedure TSetFile.ReadFromStream(const pcStream: TSettingsInput);
begin
  Assert(pcStream <> nil);
  fbPreserveFileFormat := pcStream.Read(REG_PRESERVE_FILE_FORMAT, False);
  fiBomlessCodePage := pcStream.Read(REG_BOMLESS_CODE_PAGE, 0);
end;

procedure TSetFile.WriteToStream(const pcOut: TSettingsOutput);
begin
  Assert(pcOut <> nil);
  pcOut.Write(REG_PRESERVE_FILE_FORMAT, fbPreserveFileFormat);
  pcOut.Write(REG_BOMLESS_CODE_PAGE, fiBomlessCodePage);
end;

end.
