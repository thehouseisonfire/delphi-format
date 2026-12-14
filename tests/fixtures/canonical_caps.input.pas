UNIT Caps;

INTERFACE

TYPE
  TDemo = CLASS
  STRICT PRIVATE
    FLabel: STRING[50];
  PUBLIC
    PROCEDURE SetFlag(OUT Flag: BOOLEAN); VIRTUAL;
    PROPERTY LabelText: sTrInG READ FLabel WRITE FLabel;
  END;
  TCallback = REFERENCE TO PROCEDURE(OUT Value: ULONG_ALIAS);

IMPLEMENTATION

PROCEDURE TDemo.SetFlag(OUT Flag: bOOLEAN);
VAR
  A: aNSIsTRING;
  W: WIDESTRING;
  U: uNICODEsTRING;
  Q: System.uNICODEsTRING;
  Custom: Other.uNICODEsTRING;
  Encoded: utf8string;
  Bytes: rawbytestring;
  B: BYTEBOOL;
  Count: nATIVEiNT;
  P: POINTER;
  &String: INTEGER;
BEGIN
  P:=NIL;
  Flag:=TRUE AND NOT FALSE;
  WRite('NIL, END, unicodeString; café');
  WRite(NIL);
  Self.SystemCall;
  Self.WideString;
  &String:=1;Flag:=FALSE;
  {$IFDEF DEBUG}
  WRite('debug');
  {$ELSE}
  WRite('release');
  {$ENDIF}
  EXit;
END;

END.

IF Foo THEN WRite(E.Message);
