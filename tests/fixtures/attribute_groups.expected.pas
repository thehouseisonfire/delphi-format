program AttributeGroups;
uses System.SysUtils;
type
  TChoice = (First, Second);
  TChoices = set of TChoice;
  TTagAttribute = class(TCustomAttribute)
    constructor Create(Value: Integer);
  end;
  TFlagsAttribute = class(TCustomAttribute)
    constructor Create(Choices: TChoices);
  end;

  [Tag(1)]
  TSingle = class end;

  {$IFDEF FIRST_ATTRIBUTE}[Tag(2)]{$ENDIF}
  { Second attribute on the same declaration }
  {$IFDEF SECOND_ATTRIBUTE}[Tag((2 +3) * 4)]{$ENDIF}
  [Flags([First, Second])]
  TMultiple = class end;
  TBoundary = class
  public
    type TNested = Integer;
    [Tag(3)]
    [Tag(4)]
    procedure Touch;
  end;
const
  Boundary = 1;

  constructor TTagAttribute.Create(Value: Integer);
  begin
  end;

  constructor TFlagsAttribute.Create(Choices: TChoices);
  begin
  end;

  procedure TBoundary.Touch;
  begin
  end;

begin
end.
