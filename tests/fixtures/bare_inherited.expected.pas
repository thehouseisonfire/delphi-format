program BareInherited;

type
  TState = record
    Ready: Boolean;
  end;
  TBase = class
    function Test(Flag: Boolean): Boolean; virtual;
    function State(Flag: Boolean): TState;
    function Other: Boolean;
  end;
  TChild = class(TBase)
    function Test(Flag: Boolean): Boolean; override;
  end;

  function TBase.Test(Flag: Boolean): Boolean;
  begin
    Result := Flag;
  end;

  function TBase.State(Flag: Boolean): TState;
  begin
    Result.Ready := Flag;
  end;

  function TBase.Other: Boolean;
  begin
    Result := True;
  end;

  function Pick(A, B: Boolean): Boolean;
  begin
    Result := A or B;
  end;

  function TChild.Test(Flag: Boolean): Boolean;
  const
    Values: array[Boolean] of Boolean = (False, True);
  begin
    Result := inherited and Flag;
    Result := inherited;
    Result := (inherited);
    Result := Values[inherited];
    Result := Pick(inherited, False);
    if inherited then Result := True;
    while inherited do Break;
    if Flag then Result := inherited else Result := False;
    Result := inherited Test(Flag);
    Result := inherited State(True).Ready;
    Result := inherited Other;
    Result := inherited
  end;

begin
end.
