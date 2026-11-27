param([Parameter(Mandatory)][string]$Archive)

$ErrorActionPreference = 'Stop'
# A disposable install directory and exact restoration of the user's PATH.
$work = Join-Path ([IO.Path]::GetTempPath()) ('JCF check ' + [Guid]::NewGuid())
$previousLocalAppData = $env:LOCALAPPDATA
$key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
$previousPath = $key.GetValue('Path', $null, 'DoNotExpandEnvironmentNames')
if ($null -ne $previousPath) {
    $previousKind = $key.GetValueKind('Path')
}

try {
    $env:LOCALAPPDATA = Join-Path $work ('Instala' + [char]0x00e7 + [char]0x00e3 + 'o ' + [char]0x0151)
    $destination = Join-Path $env:LOCALAPPDATA 'JCF'
    $unpack = Join-Path $work 'Package'
    Expand-Archive -LiteralPath $Archive -DestinationPath $unpack
    $package = (Get-ChildItem -LiteralPath $unpack -Directory).FullName
    $installer = Join-Path $package 'install.ps1'

    & $installer
    $installedConfig = Join-Path $destination 'pascal-format.cfg'
    Set-Content -LiteralPath $installedConfig 'old config'
    & $installer
    if ((Get-FileHash -LiteralPath $installedConfig).Hash -ne
        (Get-FileHash -LiteralPath (Join-Path $package 'pascal-format.cfg')).Hash) {
        throw 'Reinstall must restore the standard configuration'
    }

    $pathAfterInstall = $key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    $matches = @($pathAfterInstall -split ';' | Where-Object { $_ -ieq $destination })
    if ($matches.Count -ne 1) { throw 'Install must add exactly one PATH entry' }

    $source = Join-Path $work ('Unit edi' + [char]0x00e7 + [char]0x00e3 + 'o.pas')
    Set-Content -LiteralPath $source -Encoding Ascii -Value @('program Demo;', 'begin', 'A:=1;', 'end.')
    & (Join-Path $destination 'jformat.cmd') $source
    if ($LASTEXITCODE -ne 0 -or (Get-Content -LiteralPath $source)[2] -cne '  A := 1;') {
        throw 'Installed wrapper did not format the source'
    }
    & (Join-Path $destination 'install.ps1') -Uninstall
    & $installer -Uninstall
    if (Test-Path -LiteralPath $destination) { throw 'Uninstall left the installation directory' }
    $pathAfterRemoval = $key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    if ($pathAfterRemoval -cne [string]$previousPath) { throw 'Uninstall did not restore PATH contents' }
} finally {
    $currentPath = $key.GetValue('Path', $null, 'DoNotExpandEnvironmentNames')
    if ($null -ne $previousPath) {
        if ($currentPath -cne $previousPath) {
            $key.SetValue('Path', $previousPath, $previousKind)
        }
    } elseif ($null -ne $currentPath) {
        $key.DeleteValue('Path')
    }
    $key.Dispose()
    $env:LOCALAPPDATA = $previousLocalAppData
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Force -Recurse }
}

Write-Host 'Install, update, wrapper and uninstall verified.'
