# JCF 1.1.0

A distribuição usa a tag `jcf-v1.1.0`. A versão anterior da distribuição foi 1.0.1. A nova versão inclui o modo de verificação `-check`, melhorias no perfil conservador e avaliação explícita de opções do Delphi 10.2 Tokyo. A versão interna mostrada em `-?` continua sendo a versão herdada do formatador.

## Compatibilidade e validação

| Delphi 10.2 Tokyo | Casos | Compilaram e executaram | Rejeitados pelo compilador | Saídas exatas do formatador | Rejeições seguras do formatador |
| --- | ---: | ---: | ---: | ---: | ---: |
| Win32 | 258 | 203 | 55 | 192 | 66 |
| Win64 | 258 | 203 | 55 | 192 | 66 |

A [matriz completa](tokyo-ifopt-matrix.tsv) registra as configurações iniciais, os diagnósticos e os resultados dos formatadores Linux e Windows. Cada compilador preservou os 169 casos suportados e as nove rejeições seguras da matriz anterior. A extensão cobre espaços, tabulações, sufixos, listas de opções, formas longas e diretivas em ramos inativos.

As versões otimizadas e com verificações de execução passaram em todos os testes aplicáveis, 83 de 85 no Linux x64 e 82 de 85 no Windows x64. Em cada plataforma, o monitoramento de 528 execuções rejeitadas confirmou o código 7, a ausência de arquivos temporários de gravação e a preservação do original, do backup e do destino nos quatro modos da CLI.

No corpus CashPDV r8265, 1.445 de 1.721 arquivos foram formatados, 259 permaneceram iguais e 17 falharam com os bytes originais preservados. As 1.721 saídas coincidiram com os hashes aprovados nas duas plataformas. A segunda passagem não alterou arquivos. O [relatório de validação](validation.md) registra os resultados agregados.

## Limites da avaliação

O perfil distribuído mantém a seleção explícita de ramos desativada e preserva regiões condicionais completas. Para habilitar `IFOPT`, forneça os símbolos e as opções reais do projeto Tokyo, incluindo `VER320` e exatamente um entre `WIN32` e `WIN64`. Opções sem estado conhecido, includes ativos e pilhas de opções podem impedir a seleção. Formas aceitas pelo compilador que estejam fora do subconjunto documentado podem ser rejeitadas com segurança. Consulte a [referência de IFOPT](ifopt-tokyo.md) e o [contrato de arquivos](../README.md#filesystem-metadata).

## Pacotes e reprodução

- Linux x64 usa Free Pascal 3.2.2 e FCL. Execute `bash build.sh`. O workflow de distribuição compila em Ubuntu 22.04.
- Windows x64 usa Free Pascal 3.2.2 com o alvo Win64. Execute `powershell.exe -NoProfile -File .\distribution\build-windows.ps1`. Informe `-Compiler` se o compilador estiver fora do PATH.
- Execute `python -B -m unittest discover -s tests -v`. Em cada plataforma, execute `python distribution/package.py 1.1.0 artifacts` e valide o arquivo gerado com `distribution/check-package.py`. O teste verifica o perfil empacotado, a formatação de fixtures e os códigos 0, 8 e 7 de `-check`. O script `distribution/check-install.ps1` testa instalação, atualização e desinstalação no Windows.
- O [guia de distribuição](distribuicao.md) descreve a instalação e a verificação dos arquivos com `SHA256SUMS.txt`.

O [workflow de release](../.github/workflows/release.yml) é acionado pela tag. Ele compila nas duas plataformas, verifica os pacotes, compara as saídas e cria um rascunho com os arquivos e seus hashes. A publicação usa o rascunho após a revisão dos artefatos.
