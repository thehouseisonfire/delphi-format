program NumericSelectors;

uses System.SysUtils;

type
  TRange = 1 .. 9;
  THexRange = $A .. $F;

var
  Text : String;
  Value: Double;
begin
  Text := 1.ToString;
  Text := 1.ToString;
  Text := $AF.ToString;
  Text := (1).ToString;
  Text := 1.25.ToString;
  Text := 1. .ToString;
  Text := 1.ToHexString(2);
  Value := 1.;
  Value := 1.25e-2 + 2E+3;
  Value := 1e2;
  Value := $AF + $10;
  if 1 in [1 .. 9] then
    Text := Text + IntToStr(2);
end.
