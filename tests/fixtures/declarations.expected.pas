program Declarations;

type
  TImageRecord = record
    Img  : TJPEGImage;
    Name : String;
    Count: Integer;
  end;

  TImageStore = class
  private
    Img  : TJPEGImage;
    Name : String;
    Count: Integer;
    property Items[Key : Integer;
                   Name: String]: Integer read GetItem;
  end;

const
  First  = 1;
  Second = 2;
  Other  = 3;
  Plain  = 4;

var
  Imagem : TJPEGImage;
  Recurso: TResourceStream;
  Count  : Integer;
  A      : Integer;
  AB     : Integer;

  procedure Work(Img : Integer;
                 Name: String;
                 I   : Integer);
  begin
  end;

begin
end.
