program Demo;
type
  TPlain = procedure;
  TCallback = reference to procedure ;
  TWithArg = reference to procedure (X: Integer);
  TFunc = reference to function: Integer;
  TMap = reference to function (X: Integer): Integer;
var
  Callback: TCallback;
  X, Y    : Integer;
  procedure Run(Work: TCallback); overload;
  begin
    Work;
  end;
  procedure Run(Work: TWithArg); overload;
  begin
    Work(1);
  end;
  procedure Run(Work: TFunc); overload;
  begin
    X := Work();
  end;
  procedure Named;
  begin
    Run(procedure begin X := 1; end);
    Run(procedure { callback } var N: Integer; begin N := 2; end);
    Run(procedure (X: Integer) begin Y := X; end);
    Run(function: Integer begin Result := 3; end);
    Callback := procedure begin X := 4; end;
  end;
begin
  Named;
end.
