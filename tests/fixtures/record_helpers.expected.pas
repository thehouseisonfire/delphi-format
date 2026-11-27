program Demo;
uses System.Types;
type
  TKind = (First, Second);
  TData = record
    Helper: Integer;
  end;
  TKindHelper = record helper for TKind
  public
    function IsFirst: Boolean;
  end;
  TDataHelper = record helper for TData
    procedure SetHelper;
  end;
  TPointHelper = record helper for System.Types.TPoint
  end;
  function TKindHelper.IsFirst: Boolean;
  begin
    Result := Self = First;
  end;
  procedure TDataHelper.SetHelper;
  begin
    Helper := 10;
  end;
begin
end.
