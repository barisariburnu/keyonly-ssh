$ErrorActionPreference = 'Stop'
$script:KeyOnlyRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$schema = '{"commands":["audit","install-key","apply","verify","harden","rollback","cleanup-backups"],"options":["--env-file","--yes","--backup-id","--json"],"configKeys":["KEYONLY_HOST","KEYONLY_PORT","KEYONLY_USER","KEYONLY_PRIVATE_KEY_PATH","KEYONLY_PUBLIC_KEY_PATH","KEYONLY_HOST_KEY_FINGERPRINT","KEYONLY_TARGET_OS","KEYONLY_SERVICE_NAME","KEYONLY_BACKUP_ROOT","KEYONLY_BACKUP_POLICY","KEYONLY_REQUIRE_PUBLICKEY_ONLY","KEYONLY_DISABLE_PASSWORD_AUTH","KEYONLY_DISABLE_KBD_INTERACTIVE","KEYONLY_REPORT_DIR","KEYONLY_CONNECT_TIMEOUT_SECONDS"],"exitCodes":{"0":"success","10":"configuration","20":"dependency","30":"host-fingerprint","40":"key-authentication","50":"privilege","60":"unsupported-layout","70":"service-health","80":"post-key-verification","81":"password-authentication","90":"rollback"}}'
$usage = 'Usage: keyonly-ssh <audit|install-key|apply|verify|harden|rollback|cleanup-backups> [--env-file PATH] [--yes] [--backup-id ID] [--json]'
if ($args -contains '--json-schema') { $schema; exit 0 }
if ($args.Count -eq 0 -or $args[0] -in @('--help','-h')) { $usage; exit 0 }
$commandName = $args[0]
if ($commandName -notin @('audit','install-key','apply','verify','harden','rollback','cleanup-backups')) { [Console]::Error.WriteLine($usage); exit 10 }
$envFile = '.env'; $backupId = ''; $yes = $false; $json = $false; $seen = @{}
for ($index = 1; $index -lt $args.Count; $index++) {
    $option = $args[$index]
    if ($seen.ContainsKey($option)) { exit 10 }
    switch ($option) {
        '--env-file' { if (++$index -ge $args.Count) { exit 10 }; $seen[$option]=$true; $envFile=$args[$index] }
        '--backup-id' { if (++$index -ge $args.Count) { exit 10 }; $seen[$option]=$true; $backupId=$args[$index] }
        '--yes' { $seen[$option]=$true; $yes=$true }
        '--json' { $seen[$option]=$true; $json=$true }
        '--help' { $usage; exit 0 }
        default { exit 10 }
    }
}
if ($commandName -eq 'rollback') { if ($backupId -cnotmatch '^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$') { exit 10 } }
elseif ($backupId) { exit 10 }

. (Join-Path $script:KeyOnlyRoot 'lib\powershell\DotEnv.ps1')
. (Join-Path $script:KeyOnlyRoot 'lib\powershell\SshClient.ps1')
. (Join-Path $script:KeyOnlyRoot 'lib\powershell\Workflow.ps1')
try {
    $config = Import-KeyOnlyEnv -Path $envFile
    switch ($commandName) {
        audit { Invoke-KeyOnlyAudit $config -Json:$json }
        'install-key' { Install-KeyOnlyKey $config -Json:$json }
        apply { Invoke-KeyOnlyApply $config -Json:$json }
        verify { Test-KeyOnlyState $config -Json:$json }
        harden { Invoke-KeyOnlyHarden $config -Yes:$yes -Json:$json }
        rollback { Invoke-KeyOnlyRollback $config $backupId -Json:$json }
        'cleanup-backups' { Remove-KeyOnlyBackups $config -Yes:$yes -Json:$json }
    }
} catch {
    $code = $_.Exception.Data['ExitCode']
    if (-not $code) { $code = 20 }
    [Console]::Error.WriteLine("KeyOnly SSH: $($_.Exception.Message)")
    exit [int]$code
}
