function New-KeyOnlyRemoteToken { return [guid]::NewGuid().ToString('N').Substring(0, 12) }

function Initialize-KeyOnlyWorkflow {
    param([hashtable]$Config)
    if (-not $Config.KEYONLY_REQUIRE_PUBLICKEY_ONLY -or -not $Config.KEYONLY_DISABLE_PASSWORD_AUTH -or -not $Config.KEYONLY_DISABLE_KBD_INTERACTIVE) {
        $e = [ArgumentException]::new('Version 0.1.0 requires the complete key-only policy.'); $e.Data['ExitCode'] = 10; throw $e
    }
    return New-KeyOnlyKnownHosts -Config $Config
}

function Invoke-KeyOnlyRemoteScript {
    param([hashtable]$Config, [string]$KnownHosts, [string]$ScriptName, [string[]]$Arguments, [switch]$Privileged)
    $localPath = Join-Path $script:KeyOnlyRoot "lib\remote\$ScriptName"
    foreach ($argument in $Arguments) {
        if ($argument -cnotmatch '^[A-Za-z0-9_./:-]+$') { throw 'Unsafe remote argument.' }
    }
    $policyPath = Join-Path $script:KeyOnlyRoot 'lib\remote\policy-linux.sh'
    $transactionPath = Join-Path $script:KeyOnlyRoot 'lib\remote\transaction-linux.sh'
    $body = ((@($policyPath, $transactionPath, $localPath) | ForEach-Object {
        [IO.File]::ReadAllText($_)
    }) -join "`n").Replace("`r`n", "`n")
    $payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($body))
    $prefix = if ($Privileged) { '/usr/bin/sudo /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin ' } else { '' }
    $command = "${prefix}/bin/bash -o pipefail -c 'printf %s $payload | /usr/bin/base64 -d | /bin/bash -s -- " + ($Arguments -join ' ') + "'"
    return @(Invoke-KeyOnlySsh -Config $Config -KnownHosts $KnownHosts -Command $command -AllocateTty:$Privileged -PreserveExitCode) -join "`n"
}

function Get-KeyOnlyAudit {
    param([hashtable]$Config, [string]$KnownHosts, [switch]$ForRollback)
    $auditArguments = @('--require-live-service', '--target-user', [string]$Config.KEYONLY_USER)
    if ($ForRollback) { $auditArguments += '--for-rollback' }
    $text = Invoke-KeyOnlyRemoteScript -Config $Config -KnownHosts $KnownHosts -ScriptName 'audit-linux.sh' -Arguments $auditArguments -Privileged
    $values = @{}
    foreach ($line in ($text -split "`r?`n")) { if ($line -cmatch '^(?<k>[A-Z_]+)=(?<v>[^\r\n]*)$') { $values[$matches.k] = $matches.v } }
    if ($values.INCLUDE_LAYOUT -ne 'supported' -or $values.SERVICE_NAME -notin @('ssh.service','sshd.service') -or $values.SSHD_BIN -notin @('/usr/sbin/sshd','/sbin/sshd')) {
        $e = [InvalidOperationException]::new('Unsupported SSH layout.'); $e.Data['ExitCode'] = 60; throw $e
    }
    return @{ Text = $text; Values = $values }
}

function Get-KeyOnlyPublicFingerprint {
    param([hashtable]$Config)
    $keygen = (Get-Command ssh-keygen -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $output = @(& $keygen -lf $Config.KEYONLY_PUBLIC_KEY_PATH 2>$null)
    if ($LASTEXITCODE -ne 0 -or (($output -join ' ') -notmatch '(SHA256:[A-Za-z0-9+/]{43}=?)')) { throw 'Public key fingerprint failed.' }
    return $matches[1]
}

function Write-KeyOnlyReport {
    param([hashtable]$Config, [string]$Command, [string]$Status, [hashtable]$Fields, [switch]$Json)
    $reportDir = [IO.Path]::GetFullPath([string]$Config.KEYONLY_REPORT_DIR)
    New-Item -ItemType Directory -Path $reportDir -Force | Out-Null
    $stamp = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH-mm-ssZ')
    $path = Join-Path $reportDir "$stamp-$Command.txt"
    $data = [ordered]@{ TOOL='KeyOnly SSH'; COMMAND=$Command; STATUS=$Status; HOST=$Config.KEYONLY_HOST; PORT=$Config.KEYONLY_PORT; USER=$Config.KEYONLY_USER; HOST_FINGERPRINT=$Config.KEYONLY_HOST_KEY_FINGERPRINT }
    foreach ($key in $Fields.Keys) { $data[$key] = [string]$Fields[$key] }
    $text = ($data.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join "`r`n"
    if ($text -match 'BEGIN (OPENSSH|RSA|EC|DSA) PRIVATE KEY|AAAAC3|password=|passphrase=') { throw 'Report redaction rejected unsafe content.' }
    [IO.File]::WriteAllText($path, $text + "`r`n", [Text.UTF8Encoding]::new($false))
    $script:KeyOnlyReportPath = $path
    if ($Json) { [pscustomobject]@{ tool='KeyOnly SSH'; command=$Command; status=$Status; host=$Config.KEYONLY_HOST; port=$Config.KEYONLY_PORT; report=$path } | ConvertTo-Json -Compress }
    else { "KeyOnly SSH: $Command ($Status)`nReport: $path" }
}

function Invoke-KeyOnlyAudit {
    param([hashtable]$Config, [switch]$Json)
    $known = Initialize-KeyOnlyWorkflow $Config; $audit = Get-KeyOnlyAudit $Config $known
    $fp = Get-KeyOnlyPublicFingerprint $Config
    Write-KeyOnlyReport $Config 'audit' 'success' @{ PUBLIC_KEY_FINGERPRINT=$fp; TARGET_OS=$audit.Values.TARGET_OS; SERVICE=$audit.Values.SERVICE_NAME } -Json:$Json | Out-Host
}

function Install-KeyOnlyKey {
    param([hashtable]$Config, [switch]$Json)
    $known = Initialize-KeyOnlyWorkflow $Config; $token = New-KeyOnlyRemoteToken
    $scriptName = ".keyonly-script-$token"; $keyName = ".keyonly-upload.$token"
    Copy-KeyOnlyToRemote $Config $known (Join-Path $script:KeyOnlyRoot 'lib\remote\install-key-linux.sh') $scriptName -AllowPassword | Out-Null
    Copy-KeyOnlyToRemote $Config $known $Config.KEYONLY_PUBLIC_KEY_PATH $keyName -AllowPassword | Out-Null
    try {
        $command = "bash `"`$HOME/$scriptName`" --uploaded-key `"`$HOME/$keyName`" --target-user $($Config.KEYONLY_USER)"
        Invoke-KeyOnlySsh $Config $known $command -AllowPassword | Out-Null
    } finally { try { Invoke-KeyOnlySsh $Config $known "rm -f `"`$HOME/$scriptName`" `"`$HOME/$keyName`"" -AllowPassword | Out-Null } catch {} }
    Invoke-KeyOnlySsh $Config $known 'true' | Out-Null
    Write-KeyOnlyReport $Config 'install-key' 'success' @{ PUBLIC_KEY_FINGERPRINT=(Get-KeyOnlyPublicFingerprint $Config); KEY_LOGIN='success' } -Json:$Json | Out-Host
}

function Invoke-KeyOnlyApply {
    param([hashtable]$Config, [switch]$Json)
    $known = Initialize-KeyOnlyWorkflow $Config; Invoke-KeyOnlySsh $Config $known 'true' | Out-Null; $audit = Get-KeyOnlyAudit $Config $known
    $transactionId = New-KeyOnlyRemoteToken
    $backupId = $null
    try {
        $text = Invoke-KeyOnlyRemoteScript $Config $known 'apply-linux.sh' @(
            '--service', $audit.Values.SERVICE_NAME, '--sshd-bin', $audit.Values.SSHD_BIN,
            '--backup-root', $Config.KEYONLY_BACKUP_ROOT, '--transaction-id', $transactionId
        ) -Privileged
        if ($text -notmatch '(?m)^BACKUP_ID=(?<id>[0-9]{8}-[0-9]{6}-[0-9a-f]{6})\r?$') {
            throw (New-KeyOnlyTransportException 70 'Apply did not return a backup ID.')
        }
        $backupId = $matches.id
        try { Invoke-KeyOnlySsh $Config $known 'true' | Out-Null }
        catch { throw (New-KeyOnlyTransportException 80 'Fresh SSH key login failed after reload.') }
        Test-KeyOnlyPasswordRejected $Config $known | Out-Null
        Invoke-KeyOnlyRemoteScript $Config $known 'finish-linux.sh' @('commit', $transactionId) -Privileged | Out-Null
    } catch {
        $failure = $_
        try {
            Invoke-KeyOnlyRemoteScript $Config $known 'finish-linux.sh' @('abort', $transactionId) -Privileged | Out-Null
        } catch {
            Write-Warning 'Immediate rollback could not be confirmed. A staged change has a server-side rollback timer.'
            if ($backupId) { Write-Warning "Backup ID $backupId" }
        }
        throw $failure
    }
    $script:KeyOnlyBackupId = $backupId
    Write-KeyOnlyReport $Config 'apply' 'success' @{ BACKUP_ID=$backupId; KEY_LOGIN='success'; PASSWORD_AUTH_REJECTED='true' } -Json:$Json | Out-Host
}

function Test-KeyOnlyState {
    param([hashtable]$Config, [switch]$Json)
    $known = Initialize-KeyOnlyWorkflow $Config; Invoke-KeyOnlySsh $Config $known 'true' | Out-Null; $audit = Get-KeyOnlyAudit $Config $known
    Invoke-KeyOnlyRemoteScript $Config $known 'verify-linux.sh' @('--service',$audit.Values.SERVICE_NAME,'--sshd-bin',$audit.Values.SSHD_BIN) -Privileged | Out-Null
    Test-KeyOnlyPasswordRejected $Config $known | Out-Null
    Write-KeyOnlyReport $Config 'verify' 'success' @{ KEY_LOGIN='success'; PASSWORD_AUTH_REJECTED='true' } -Json:$Json | Out-Host
}

function Invoke-KeyOnlyHarden {
    param([hashtable]$Config, [switch]$Yes, [switch]$Json)
    $known = Initialize-KeyOnlyWorkflow $Config
    try { Invoke-KeyOnlySsh $Config $known 'true' | Out-Null } catch { Install-KeyOnlyKey $Config | Out-Null }
    Invoke-KeyOnlyApply $Config | Out-Null
    Write-KeyOnlyReport $Config 'harden' 'success' @{ BACKUP_ID=$script:KeyOnlyBackupId; KEY_LOGIN='success'; PASSWORD_AUTH_REJECTED='true' } -Json:$Json | Out-Host
    Remove-KeyOnlyBackups $Config -KnownHosts $known -BackupId $script:KeyOnlyBackupId -Yes:$Yes
}

function Invoke-KeyOnlyRollback {
    param([hashtable]$Config, [string]$BackupId, [switch]$Json)
    $known = Initialize-KeyOnlyWorkflow $Config; $audit = Get-KeyOnlyAudit $Config $known -ForRollback
    Invoke-KeyOnlyRemoteScript $Config $known 'rollback-linux.sh' @('--service',$audit.Values.SERVICE_NAME,'--sshd-bin',$audit.Values.SSHD_BIN,'--backup-root',$Config.KEYONLY_BACKUP_ROOT,'--backup-id',$BackupId) -Privileged | Out-Null
    Invoke-KeyOnlySsh $Config $known 'true' | Out-Null
    Write-KeyOnlyReport $Config 'rollback' 'success' @{ BACKUP_ID=$BackupId } -Json:$Json | Out-Host
}

function Remove-KeyOnlyBackups {
    param([hashtable]$Config, [string]$KnownHosts, [string]$BackupId, [switch]$Yes, [switch]$Json)
    if (-not $KnownHosts) { $KnownHosts = Initialize-KeyOnlyWorkflow $Config }
    $policy = $Config.KEYONLY_BACKUP_POLICY
    if ($policy -eq 'keep') { Write-KeyOnlyReport $Config 'cleanup-backups' 'success' @{ BACKUP_CLEANUP='kept' } -Json:$Json | Out-Host; return }
    if (-not $Yes) {
        $expected = if ($policy -eq 'delete-on-success') { $BackupId } else { 'DELETE OLD BACKUPS' }
        if ((Read-Host "Type $expected to confirm") -cne $expected) { return }
    }
    if ($policy -eq 'delete-on-success') {
        if ($BackupId -notmatch '^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$') { throw 'A current backup ID is required.' }
        $args = @('delete','--backup-root',$Config.KEYONLY_BACKUP_ROOT,'--backup-id',$BackupId,'--confirmed')
    } else { $args = @('retain-latest','--backup-root',$Config.KEYONLY_BACKUP_ROOT,'--confirmed') }
    Invoke-KeyOnlyRemoteScript $Config $KnownHosts 'backup-linux.sh' $args -Privileged | Out-Null
    Write-KeyOnlyReport $Config 'cleanup-backups' 'success' @{ BACKUP_CLEANUP='completed' } -Json:$Json | Out-Host
}
