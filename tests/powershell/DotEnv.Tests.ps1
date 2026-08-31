$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
. "$root\lib\powershell\DotEnv.ps1"

$valid = Import-KeyOnlyEnv -Path "$root\tests\fixtures\env\valid.env"
if ($valid.KEYONLY_PORT -ne 22) { throw 'port normalization failed' }
if ($valid.KEYONLY_BACKUP_POLICY -ne 'keep') { throw 'policy default failed' }
if ($valid.KEYONLY_PRIVATE_KEY_PATH -notlike '*client key') { throw 'spaced path changed' }

try {
    Import-KeyOnlyEnv -Path "$root\tests\fixtures\env\injection.env" | Out-Null
    throw 'injection fixture unexpectedly accepted'
}
catch {
    if ($_.Exception.Message -eq 'injection fixture unexpectedly accepted') { throw }
}

function Assert-RejectedEnv {
    param([string]$Name, [string]$Content)
    $candidate = Join-Path "$root\tests\fixtures\env" ".reject-$Name.env"
    try {
        [System.IO.File]::WriteAllText($candidate, $Content)
        try {
            Import-KeyOnlyEnv -Path $candidate | Out-Null
            throw "$Name unexpectedly accepted"
        }
        catch {
            if ($_.Exception.Message -eq "$Name unexpectedly accepted") { throw }
        }
    }
    finally {
        Remove-Item -LiteralPath $candidate -Force -ErrorAction SilentlyContinue
    }
}

$base = Get-Content -Raw "$root\tests\fixtures\env\valid.env"
Assert-RejectedEnv duplicate ($base + "`nKEYONLY_PORT=2222")
Assert-RejectedEnv unknown ($base + "`nKEYONLY_SSH_PASSWORD=secret")
Assert-RejectedEnv port ($base.Replace('KEYONLY_PORT=22','KEYONLY_PORT=70000'))
Assert-RejectedEnv boolean ($base.Replace('KEYONLY_REQUIRE_PUBLICKEY_ONLY=true','KEYONLY_REQUIRE_PUBLICKEY_ONLY=yes'))
Assert-RejectedEnv backup-root ($base.Replace('KEYONLY_BACKUP_ROOT=/root/keyonly-ssh-backups','KEYONLY_BACKUP_ROOT=/tmp/backups'))

'POWERSHELL_DOTENV_TESTS_OK'
