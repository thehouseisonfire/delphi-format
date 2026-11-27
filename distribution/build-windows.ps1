param([string]$Compiler = 'fpc.exe')

$ErrorActionPreference = 'Stop'
$compilerPath = (Get-Command $Compiler -CommandType Application).Source
$root = Split-Path -Parent $PSScriptRoot
$units = Join-Path ([IO.Path]::GetTempPath()) ('jcf-' + [Guid]::NewGuid())
New-Item -ItemType Directory -Path $units | Out-Null
Push-Location (Join-Path $root 'App')
try {
    $options = @('-dJCF_WINDOWS_RELEASE', '-Twin64', '-Px86_64', '-Mobjfpc', '-Schi', '-CX', '-O3', '-XXs', '-B',
                 '-Fi../Include', '-Fu../lazutils', "-FU$units", "-FE$root", '-opascal-format.exe')
    & $compilerPath pascal_format.dpr @options
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
} finally {
    Pop-Location
    Remove-Item -LiteralPath $units -Recurse -Force
}
