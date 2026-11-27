param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$destination = Join-Path $env:LOCALAPPDATA 'JCF'
$files = @('pascal-format.exe', 'pascal-format.cfg', 'jformat.cmd', 'install.ps1',
           'LEIA-ME.md', 'LICENSE.md', 'NOTICE.md', 'licenses-fpc', 'licenses-lazutils')

if ($Uninstall) {
    foreach ($file in $files) {
        $target = Join-Path $destination $file
        if (Test-Path -LiteralPath $target) {
            Remove-Item -LiteralPath $target -Force -Recurse
        }
    }
    if ((Test-Path -LiteralPath $destination) -and
        @(Get-ChildItem -LiteralPath $destination -Force).Count -eq 0) {
        Remove-Item -LiteralPath $destination
    }
} else {
    foreach ($file in $files) {
        if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $file))) {
            throw "Arquivo ausente no pacote: $file"
        }
    }
    if ($PSScriptRoot -ne $destination) {
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        foreach ($file in $files) {
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $destination -Recurse -Force
        }
    }
}

# Preserve variables and the existing registry value type in the user's PATH.
$key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
try {
    $rawPath = $key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    $entries = @()
    if ($rawPath -ne '') {
        $entries = @($rawPath -split ';' | Where-Object {
            $_.TrimEnd('\') -ine $destination
        })
    }
    if (-not $Uninstall) {
        $entries = @($destination) + $entries
    }
    $newPath = $entries -join ';'
    if ($newPath -cne $rawPath) {
        $kind = 'ExpandString'
        if ($key.GetValueNames() -contains 'Path') {
            $kind = $key.GetValueKind('Path')
        }
        if ($newPath -eq '') {
            $key.DeleteValue('Path', $false)
        } else {
            $key.SetValue('Path', $newPath, $kind)
        }

        if (-not ('JcfEnvironment' -as [type])) {
            Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class JcfEnvironment {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr SendMessageTimeout(IntPtr window, uint message,
        UIntPtr wParam, string lParam, uint flags, uint timeout, out UIntPtr result);
}
'@
        }
        $result = [UIntPtr]::Zero
        [void][JcfEnvironment]::SendMessageTimeout([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero,
            'Environment', 2, 1000, [ref]$result)
    }
} finally {
    $key.Dispose()
}

if ($Uninstall) {
    Write-Host 'JCF removido. Abra um novo terminal.'
} else {
    Write-Host "JCF instalado em $destination. Abra um novo terminal."
}
