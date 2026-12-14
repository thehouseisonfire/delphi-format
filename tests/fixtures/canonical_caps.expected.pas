unit Caps;

interface

type
  TDemo = class
  strict private
    FLabel: String[50];
  public
    procedure SetFlag(out Flag: Boolean); virtual;
    property LabelText: String read FLabel write FLabel;
  end;
  TCallback = reference to procedure (out Value: ULONG_ALIAS);

implementation

procedure TDemo.SetFlag(out Flag: Boolean);
var
  A      : AnsiString;
  W      : WideString;
  U      : UnicodeString;
  Q      : System.UnicodeString;
  Custom : Other.uNICODEsTRING;
  Encoded: UTF8String;
  Bytes  : RawByteString;
  B      : ByteBool;
  Count  : NativeInt;
  P      : Pointer;
  &String: Integer;
begin
  P := nil;
  Flag := True and not False;
  WRite('NIL, END, unicodeString; café');
  WRite(nil);
  Self.SystemCall;
  Self.WideString;
  &String := 1; Flag := False;
  {$IFDEF DEBUG}
  WRite('debug');
  {$ELSE}
  WRite('release');
  {$ENDIF}
  EXit;
end;

end.

IF Foo THEN WRite(E.Message);
