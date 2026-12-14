program DeclarationGroups;

type
  TIntArray = array[0..1] of Integer;

  TRecord = record
    Id       : Integer;
    ValueText: String;
    Flag     : Boolean;

    X: Integer;
    ADeclarationTooLongToAlign: Integer;
    Ender: Integer;
  end;

const
  Id    : Integer   = 1;
  Values: TIntArray = (1,
                    2);
  Name  : String    = 'demo';

var
  Count      : Integer;
  Description: String;
  Sum        : Integer;

  A: Integer;
  // New logical group.
  BB : Integer;
  CCC: Integer;

  procedure Consume(
    A         : Integer;
    Display   : String;
    Found     : Boolean;
    const List: array of
      Integer);
  begin
  end;

begin
end.
