program EscapedIdentifiers;

type
  TProbe = class
  public
    type &Type = Integer;
    function &End(const &Preço: &Type): &Type;
  end;

  function TProbe.&End(const &Preço: &Type): &Type;
  var
    &Ação: Integer;
  begin
    &Ação := &Preço + 1;
    Result := &Ação;
  end;

  procedure &Begin;
  begin
    WriteLn('Literal &Type and &End');
  end;

var
  &Div  : TProbe;
  &Plain: TProbe.&Type;
begin
  &Plain := &Div.&End(2);
  &Begin;
end.
