program Demo;
type
  TAção = class
  private
    FCódigo: Integer;
  public
    procedure Atualização;
    property Preço: Integer read FCódigo write FCódigo;
  end;
var
  Órgão: TAção;
  procedure TAção.Atualização;
  var
    Municípios2, Œuvre: Integer;
  begin
    Municípios2 := Órgão.Preço;
    Œuvre := Municípios2 * Órgão.FCódigo;
    FCódigo := Œuvre;
    WriteLn('Ação €: //literal'); // preço
  end;
begin
  Órgão.Atualização;
end.
