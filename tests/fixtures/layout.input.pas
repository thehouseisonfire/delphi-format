program Layout;

begin
    ENTRADAS         :=10;
  SAIDAS             :=20;
    PRODUCAO_ENTRADA :=30;
    Value:=10;
    Extra     := 0;
    Call(1,      2, ':=    literal');
    if A then
       Foo(1)
    else
      if B then
        Foo(2)
      else
        if C then
          Foo(3)
        else
          Foo(4);
end.
