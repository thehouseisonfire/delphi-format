program IfOptStates;
{$APPTYPE CONSOLE}
begin
{$D-,L-,YD}
{$IFOPT D-}
  WriteLn( 'debug-off' );
{$ELSE}
  WriteLn( 'debug-on' );
{$ENDIF}
{$IFOPT Y+}
  WriteLn( 'definitions' );
{$ENDIF}
{$REFERENCEINFO ON}
{$IFOPT Y+}
  WriteLn( 'wrong-reference-positive' );
{$ELSE}
  {$IFOPT Y-}
  WriteLn( 'wrong-reference-negative' );
  {$ELSE}
  WriteLn( 'reference-neither' );
  {$ENDIF}
{$ENDIF}
{$DEFINITIONINFO ON}
{$IFOPT Y+}
  WriteLn( 'definition-positive' );
{$ENDIF}
{$REFERENCEINFO OFF}
{$IFOPT Y-}
  WriteLn( 'reference-off' );
{$ENDIF}
{$Q-,Z1}
{$D+,YD,Q+,Z4}
{$IFOPT Q-}
  WriteLn( 'yd-ends-list' );
{$ELSE}
  WriteLn( 'wrong-yd-list' );
{$ENDIF}
{$IFOPT Z+}
  WriteLn( 'enum-size-one' );
{$ENDIF}
{$A16,Z4}
{$IFOPT Z+}
  WriteLn( 'a16-ends-list' );
{$ENDIF}
{$MINENUMSIZE 4}
{$IFOPT Z+}
  WriteLn( 'wrong-enum-positive' );
{$ELSE}
  {$IFOPT Z-}
  WriteLn( 'wrong-enum-negative' );
  {$ELSE}
  WriteLn( 'enum-neither' );
  {$ENDIF}
{$ENDIF}
{$ALIGN 1}
{$IFOPT A-}
  WriteLn( 'align-one' );
{$ENDIF}
end.
