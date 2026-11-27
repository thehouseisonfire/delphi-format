# Preparação da versão JCF 1.0.0

A versão da distribuição é **1.0.0** e a tag proposta é `jcf-v1.0.0`. Em 27/11/2026, a tag `v1.0.0` já existia no fork e `v1.0.0-conservative` já existia localmente. A tag nova identifica a distribuição sem mover as existentes. A versão interna de JCF mostrada em `-?` continua sendo a versão herdada do formatador.

O ponto de partida local era `main` em `c865428`, 13 commits à frente de `origin/main` em `7314044`, com a árvore limpa. O remoto de distribuição `origin` é `thehouseisonfire/delphi-format` e o remoto `upstream` é `quadroid/jcf-pascal-format`. A branch padrão do fork é `conservative-formatting`. Os dois stashes existentes foram preservados.

## Compilação e verificação

- **Linux x64**, Free Pascal 3.2.2, FCL e Free Vision. Execute `bash build.sh`. O workflow usa Ubuntu 22.04.
- **Windows x64**, Free Pascal 3.2.2 com o alvo Win64. Execute `powershell.exe -NoProfile -File .\distribution\build-windows.ps1` com o compilador no PATH ou passe `-Compiler` com o caminho de `fpc.exe`. O manifesto do processo habilita caminhos UTF-8 a partir do Windows 10 versão 1903. [Instaladores oficiais do Free Pascal](https://downloads.freepascal.org/fpc/dist/3.2.2/i386-win32/)
- Execute `python -B -m unittest discover -s tests -v` nas duas plataformas. No Windows, defina `JCF_EXECUTABLE=pascal-format.exe` no ambiente do processo de teste.
- Execute `python distribution/package.py 1.0.0 release` em cada plataforma. O pacote usa o único perfil de distribuição `pascal-format.conservative.cfg`, distribuído como `pascal-format.cfg`. `distribution/check-package.py` testa o executável extraído do pacote e grava as saídas para comparação direta entre as plataformas. `distribution/check-install.ps1` verifica o ciclo do instalador no Windows.

## Evidência local

- Windows 10 x64, build 19045. O executável nativo PE32+ importa `kernel32.dll`, `oleaut32.dll` e `user32.dll`. A suíte teve 53 testes aprovados e um ignorado pela regra preexistente de symlinks no Windows. No Linux x64, os 54 testes passaram.
- Os pacotes geraram 41 saídas idênticas byte a byte com fixtures Delphi em CP1252 e UTF-8, LF, CRLF e finais mistos com CR isolado. A diferença original no Windows vinha da comparação com o EOL nativo ao classificar comentários. O modo que preserva finais de linha agora usa a mesma classificação da referência Linux. A gramática e o perfil foram mantidos.
- No Windows, os testes cobriram o wrapper com espaços e acentos, códigos de saída 0 e 7, reinstalação do perfil canônico e desinstalação repetida. Em um repositório SVN local descartável, `svn:needs-lock` tornou o arquivo somente leitura, a formatação com backup retornou 7, a prévia preservou original e atributo, e a formatação com backup funcionou após `svn lock`. `svn unlock` restaurou o atributo.
- As macros `$EDNAME`, `$SAVE` e `$SAVEALL` foram encontradas nos binários da instalação local do Tokyo. O comando externo proposto para o Delphi foi executado com versões salvas e com a entrada ausente, validando a escrita separada e a preservação do original. A validação interativa da expansão de `$EDNAME` e do comportamento da janela com um buffer alterado no Tokyo fica pendente. O [guia de distribuição](distribuicao.md#delphi-102-tokyo--prévia-da-unit-ativa) descreve o teste com uma unit descartável.

## GitHub Releases

Após a aprovação, registre as alterações e aponte `jcf-v1.0.0` para o commit aprovado. O push dessa tag ao fork aciona o [workflow](../.github/workflows/release.yml). Ele compila, executa a suíte nas duas plataformas, testa os pacotes, compara os bytes produzidos e gera `SHA256SUMS.txt`. Se passar, cria um rascunho no GitHub Releases. Revise os artefatos, o rascunho e o arquivo **Source code** correspondente antes de publicar.

Uma execução manual de `JCF release packages` produz os artefatos de revisão sem abrir um rascunho. Para disponibilizar essa execução no GitHub, o workflow precisa existir na branch padrão do fork. A sintaxe do workflow foi verificada localmente com `actionlint`. Sua execução nos runners do GitHub fica para depois da aprovação.
