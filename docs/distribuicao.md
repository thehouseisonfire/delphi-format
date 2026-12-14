# JCF conservador

Baixe o pacote da sua plataforma na versão indicada pela equipe. Os exemplos usam a versão **1.1.0**. Cada pacote contém o executável, o perfil conservador com o nome **pascal-format.cfg** e as licenças. Use a configuração do pacote para manter o padrão da equipe. Compare o SHA-256 do arquivo baixado com o registrado em **SHA256SUMS.txt**. [GitHub Releases](https://github.com/thehouseisonfire/delphi-format/releases)

## Windows x64

O ZIP contém um executável nativo para Windows 10 versão 1903 ou posterior e Windows 11 em x64. O executável usa as bibliotecas do Windows e dispensa WSL, Lazarus, Delphi e Free Pascal. A instalação usa o PowerShell do Windows e grava apenas na conta atual.

1. Extraia o ZIP e abra o PowerShell na pasta que contém `install.ps1`.
2. Execute o instalador.

   ~~~powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
   ~~~

3. Abra um novo terminal e confirme com `jformat.cmd -?`. O instalador coloca os arquivos em `%LOCALAPPDATA%\JCF` e adiciona essa pasta ao PATH do usuário.

Use aspas para caminhos com espaços. O wrapper usa os mesmos argumentos padrão da função Fish da equipe e repassa o código de saída do executável.

~~~powershell
jformat.cmd ".\Fontes da Aplicação\Minha Unit.pas"
jformat.cmd -backup ".\Fontes da Aplicação\Minha Unit.pas"
jformat.cmd -out ".\Prévia.pas" ".\Fontes da Aplicação\Minha Unit.pas"
$LASTEXITCODE
~~~

`jformat.cmd` grava no próprio arquivo por padrão. `-backup` guarda o original em `Minha Unit.bak.pas` e pode substituir um backup anterior. `-out` grava uma cópia separada. O código `0` indica sucesso e `7` indica falha de conversão ou acesso a arquivos ou diretórios. A CLI também pode retornar outros códigos em caso de falha de configuração ou invocação. Em `cmd.exe`, consulte `%ERRORLEVEL%`. Para calcular o hash do ZIP, use `Get-FileHash -Algorithm SHA256 -LiteralPath .\jcf-1.1.0-windows-x64.zip`.

Para verificar a formatação sem gravar, execute o binário diretamente. Use o perfil que acompanha o executável.

~~~powershell
& "$env:LOCALAPPDATA\JCF\pascal-format.exe" -check ".\Fontes da Aplicação\Minha Unit.pas"
$LASTEXITCODE
~~~

Em `-check`, o código `0` indica arquivo já formatado, `8` indica alterações de formatação e `7` indica falha de processamento. A verificação aceita arquivos somente leitura e mantém o original e os backups intactos.

Para **atualizar**, feche as instâncias do formatador e execute o instalador do ZIP novo. Ele atualiza o executável e o perfil no mesmo caminho. Para **desinstalar**, execute:

~~~powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\JCF\install.ps1" -Uninstall
~~~

O script também aceita `-Uninstall` a partir de um ZIP extraído. Pode ser executado repetidamente. Se você cadastrou uma ferramenta no Delphi, remova a entrada em **Tools > Configure Tools**.

## Linux x64

Extraia `jcf-1.1.0-linux-x64.tar.gz` com `tar -xzf`. Mantenha o executável e o perfil na mesma pasta e chame o executável desse diretório ou pelo caminho completo. Uma instalação local pode ficar em `~/.local/opt/jcf`. Substitua os dois arquivos juntos para atualizar e remova a pasta para desinstalar.

~~~bash
./pascal-format -clarify -inplace -y "Fontes da Aplicação/Minha Unit.pas"
./pascal-format -clarify -out "Prévia.pas" "Fontes da Aplicação/Minha Unit.pas"
./pascal-format -check "Fontes da Aplicação/Minha Unit.pas"
~~~

Em uma instalação que já usa a função Fish da equipe, substitua juntos `~/.local/bin/jcf` e `~/.config/jcf/conservative.cfg` pelo executável e pelo perfil fornecidos. O pacote Linux é um ELF x86-64. O workflow usa Ubuntu 22.04 para limitar a versão mínima da glibc exigida pelo binário.

## SVN e arquivos somente leitura

Em fontes com `svn:needs-lock`, obtenha o lock na própria cópia de trabalho antes de usar `-inplace` ou `-backup`. Use `svn lock "Fontes da Aplicação\Minha Unit.pas"` ou **TortoiseSVN > Get lock**. Confira o lock com `svn info` e revise a alteração com `svn diff` antes do commit. O SVN normalmente libera o lock no commit. Use `svn unlock` para liberar um lock de que você não precisa mais. Mantenha o atributo somente leitura enquanto a política de bloqueio exigir. O JCF recusa a gravação em arquivos somente leitura. O modo `-out` pode gerar uma prévia em um destino gravável. [Bloqueios no Subversion](https://svnbook.red-bean.com/en/1.8/svn.advanced.locking.html)

## Delphi 10.2 Tokyo — prévia da unit ativa

A integração segura pelo menu **Tools** gera uma cópia `Unit.fmt.pas` ao lado da unit salva. A ação externa lê a última versão em disco enquanto o buffer do editor continua aberto. Salve com **Ctrl+S** antes de gerar a prévia se ela precisar refletir suas alterações recentes.

Em **Tools > Configure Tools > Add**, configure:

| Campo | Valor |
| --- | --- |
| Title | `JCF - Gerar prévia da unit ativa` |
| Program | Caminho absoluto de `pascal-format.exe` em `%LOCALAPPDATA%\JCF` |
| Working dir | A pasta de instalação do JCF |
| Parameters | `-clarify -out -f -y "$EDNAME"` |

Use **Macros** para verificar se `$EDNAME` está disponível na sua instalação. `-f` após `-out` seleciona a unit ativa como entrada e deixa o JCF escolher a saída ao lado dela. Uma unit recém-criada precisa ser salva em um arquivo antes de gerar a prévia. Se já existir uma prévia com o mesmo nome, o comando pode substituí-la. Abra a prévia para revisar e aplique as alterações somente após obter o lock exigido pelo SVN. [Macros do menu Tools da Embarcadero](https://docwiki.embarcadero.com/RADStudio/Athens/en/Transfer_Macros) · [Exemplo de ferramenta externa da Embarcadero](https://blogs.embarcadero.com/adding-tools-into-the-ide/)

O fluxo de prévia mantém a unit original intacta inclusive quando há alterações pendentes no editor ou quando o arquivo tem o atributo somente leitura. A macro `$SAVE` é documentada em versões da IDE, mas a execução depois de um salvamento cancelado ou recusado requer validação específica no Tokyo. Para formatar o próprio arquivo, use o terminal com a unit salva e fechada e reabra-a depois.

Para conferir o menu no Tokyo, use uma unit descartável com espaços e acentos no caminho. Salve, faça uma edição pendente, execute a ferramenta e compare a prévia com a versão salva. A edição deve permanecer no buffer e o original em disco deve ficar igual. Repita após salvar e com o original marcado como somente leitura. Use uma cópia de trabalho descartável para testar `svn:needs-lock`.
