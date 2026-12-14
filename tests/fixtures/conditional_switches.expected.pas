program ConditionalSwitches;

{$R+,Q-}
var
  ResultValue: Integer;
begin
{$R- range check disabled}
{$IFOPT R+}
  {$MESSAGE FATAL 'standalone R- ignored'}
    ResultValue  :=  9; //inactive
{$ELSE}
  ResultValue := 1;
{$ENDIF}

(*$RANGECHECKS ON*)
{$IFOPT R-}
  {$MESSAGE FATAL 'long RANGECHECKS ignored'}
    ResultValue  :=  8; //inactive
{$ELSE}
  ResultValue := 2;
{$ENDIF}

{$R-,Q+}
{$IFOPT Q-}
  {$MESSAGE FATAL 'combined Q+ ignored'}
    ResultValue  :=  7; //inactive
{$ELSE}
  {$IFOPT R- nested condition}
  ResultValue := 3;
  {$ELSE}
    {$MESSAGE FATAL 'combined R- ignored'}
    ResultValue  :=  6; //inactive
  {$ENDIF}
{$ENDIF}

(*$OVERFLOWCHECKS OFF*)
{$IFOPT Q+}
  {$MESSAGE FATAL 'long OVERFLOWCHECKS ignored'}
    ResultValue  :=  5; //inactive
{$ELSE}
  ResultValue := 4;
{$ENDIF}
  WriteLn(ResultValue);
end.
