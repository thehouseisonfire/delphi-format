program Continuations;

    function Calculate(AValue:Integer;
                       AFlag: Boolean;
                       AText: string): Integer;
    begin
      Result:=AValue;
    end;

begin
    Result:=CreateProcess(nil,
                          APath,
                          nil,
                          StartupInfo,
                          ProcessInformation);
     Query:='seleção' +
            ' produção' +
            ' from tabela';
    Value:=10000000+20000000+30000000 +
           (Foo(1,
                2) * AnotherCall(3,
                                 4));
    Value
        :=One+Two;
    if
       IsReady then
       Foo(0);
    if A and
       B then
       Foo(1);
    Run(
{$IFDEF ExtraArguments}
        Optional,
{$ENDIF}
        Result
    );
end.
