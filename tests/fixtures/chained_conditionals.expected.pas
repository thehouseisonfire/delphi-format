program ChainedConditionals;

var UF: String;

begin
  if UF = 'RO' then result := '11' else
  if UF = 'AC' then result := '12' else
  if UF = 'AM' then result := '13' else
  if UF = 'RR' then result := '14';
end.
