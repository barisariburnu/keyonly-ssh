$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$bash = 'C:\Program Files\Git\bin\bash.exe'
if (-not (Test-Path $bash)) { $bash = (Get-Command bash -ErrorAction Stop).Source }
$bashJson = & $bash (Join-Path $root 'bin/keyonly-ssh.sh') --help --json-schema | ConvertFrom-Json
$powerShellJson = & (Get-Process -Id $PID).Path -NoLogo -NoProfile -File (Join-Path $root 'bin\keyonly-ssh.ps1') --help --json-schema | ConvertFrom-Json
foreach ($property in @('commands','options','configKeys')) {
    if (($bashJson.$property -join '|') -cne ($powerShellJson.$property -join '|')) { throw "$property parity failed" }
}
$bashCodes = (($bashJson.exitCodes.PSObject.Properties.Name | Sort-Object) -join '|')
$powerShellCodes = (($powerShellJson.exitCodes.PSObject.Properties.Name | Sort-Object) -join '|')
if ($bashCodes -cne $powerShellCodes) { throw 'exit-code parity failed' }
if ($bashJson.commands.Count -ne 7 -or $bashJson.configKeys.Count -ne 15) { throw 'schema is incomplete' }
'CLI_PARITY_OK'
