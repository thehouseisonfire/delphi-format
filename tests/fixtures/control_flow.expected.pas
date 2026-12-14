program ControlFlow;

uses
  Zeta,
  Alpha;

{
}

var
  TextValue    : String;
  LowerCaseType: String;

begin
  if Ready then TextValue := 'single';
  if Ready then TextValue := 'yes' else TextValue := 'no';
  while Ready do Count := Count + 1;
  for Index := 1 to 3 do
    Process(Index);
  repeat Count := Count - 1 until Count = 0;
  if Ready then
  begin
    Process(0);
  end;
  if Outer then
  begin
    if Inner then Process(1)
    else Process(2);
  end;
  try Process(3);
  except
    on E: Exception do Handle(E);
  end;
  try
    Process(4);
  finally Cleanup;
  end;
end.
