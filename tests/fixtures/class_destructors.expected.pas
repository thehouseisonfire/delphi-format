program ClassDestructors;
type
  TOuter = class
  public
    type TNested = class
      class constructor Initialize;
      class destructor UnInitialize;
      destructor Destroy; override;
    end;
  end;

  class constructor TOuter.TNested.Initialize;
  begin
  end;

  class destructor TOuter.TNested.UnInitialize;
  begin
  end;

  destructor TOuter.TNested.Destroy;
  begin
    inherited;
  end;

begin
end.
