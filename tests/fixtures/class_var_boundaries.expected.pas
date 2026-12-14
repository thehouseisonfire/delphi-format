program Demo;
type
  TBase = class
  private
    FValue: Integer;
  protected
    property Value: Integer read FValue;
  end;
  TDerived = class(TBase)
  strict private
  var
    FOther: Integer;
    property Other: Integer read FOther;
    class var
    FFirst : Integer;
    FSecond: Integer;
    class property First: Integer read FFirst;
  public
    class var
    property Value;
  end;
  TRec = record
    class var N: Integer;
      class property Number: Integer read N;
  end;
begin
end.
