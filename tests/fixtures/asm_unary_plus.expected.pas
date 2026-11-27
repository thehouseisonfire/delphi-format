program AsmUnaryPlus;
var
  Values: array[0..3] of LongWord;
begin
  asm
           mov     DWord ptr Values[+4], edx
           mov     DWord ptr Values[-4], edx
           mov     DWord ptr Values[8], ecx
           mov     eax, [ebx+4]
           mov     eax, DWord ptr Values[(+4+(2*2))]
  end;
end.
