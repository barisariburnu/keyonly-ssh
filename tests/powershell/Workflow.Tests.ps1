$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:KeyOnlyRoot = $root
. (Join-Path $root 'lib\powershell\SshClient.ps1')
. (Join-Path $root 'lib\powershell\Workflow.ps1')
$temp = Join-Path ([IO.Path]::GetTempPath()) ('keyonly-workflow-' + [guid]::NewGuid().ToString('N'))
try {
    $config = @{ KEYONLY_HOST='example.test'; KEYONLY_PORT=22; KEYONLY_USER='operator'; KEYONLY_HOST_KEY_FINGERPRINT='SHA256:IkQdFaywP29Ky/qMCXR2RnUGC6HzGOF0CzogHC/wAlA'; KEYONLY_REPORT_DIR=$temp }
    Write-KeyOnlyReport $config 'audit' 'success' @{ VERIFY_STATUS='success' } | Out-Null
    if (-not (Test-Path $script:KeyOnlyReportPath)) { throw 'report was not created' }
    try { Write-KeyOnlyReport $config 'audit' 'success' @{ VALUE='password=forbidden' }; throw 'unsafe report accepted' }
    catch { if ($_.Exception.Message -eq 'unsafe report accepted') { throw } }
    foreach ($name in @('Invoke-KeyOnlyAudit','Install-KeyOnlyKey','Invoke-KeyOnlyApply','Test-KeyOnlyState','Invoke-KeyOnlyHarden','Invoke-KeyOnlyRollback','Remove-KeyOnlyBackups')) {
        if (-not (Get-Command $name -CommandType Function -ErrorAction SilentlyContinue)) { throw "missing workflow function: $name" }
    }
    function Copy-KeyOnlyToRemote { throw 'privileged helper passed through SCP' }
    function Invoke-KeyOnlySsh {
        param($Config, $KnownHosts, $Command, [switch]$AllocateTty, [switch]$PreserveExitCode)
        if ($Command -cnotmatch '^/usr/bin/sudo /usr/bin/env -i .* /usr/bin/base64 -d \| /bin/bash -s -- --target-user operator') {
            throw 'privileged helper did not run from a clean inline payload'
        }
        if (-not $AllocateTty) { throw 'sudo was invoked without a terminal' }
        'remote result'
    }
    if ((Invoke-KeyOnlyRemoteScript $config 'verified-known-hosts' 'audit-linux.sh' @('--target-user','operator') -Privileged) -ne 'remote result') {
        throw 'missing remote result'
    }

    $config.KEYONLY_BACKUP_ROOT = '/root/keyonly-test-backups'
    $script:phases = [Collections.Generic.List[string]]::new()
    $script:probeSuccess = $false
    function Initialize-KeyOnlyWorkflow { 'verified-known-hosts' }
    function Get-KeyOnlyAudit { @{ Values=@{ SERVICE_NAME='sshd.service'; SSHD_BIN='/sbin/sshd' } } }
    function New-KeyOnlyRemoteToken { '0123456789ab' }
    function Invoke-KeyOnlySsh { $script:phases.Add('key') }
    function Test-KeyOnlyPasswordRejected {
        $script:phases.Add('probe')
        if (-not $script:probeSuccess) { throw (New-KeyOnlyTransportException 81 'test probe rejected') }
    }
    function Invoke-KeyOnlyRemoteScript {
        param($Config, $KnownHosts, $ScriptName, [string[]]$Arguments, [switch]$Privileged)
        if ($Arguments[-1] -ne '0123456789ab') { throw 'unexpected transaction id' }
        if ($ScriptName -eq 'apply-linux.sh' -and $Arguments[-2] -eq '--transaction-id') {
            $script:phases.Add('stage')
            'BACKUP_ID=20261208-150000-a1b2c3'
        } elseif ($ScriptName -eq 'finish-linux.sh') {
            $script:phases.Add($Arguments[0])
        } else { throw 'unexpected remote script' }
    }
    try { Invoke-KeyOnlyApply $config; throw 'apply accepted a failing password probe' }
    catch { if ($_.Exception.Data['ExitCode'] -ne 81) { throw } }
    if (($script:phases -join ',') -ne 'key,stage,key,probe,abort') { throw 'failed probe did not abort' }
    $script:phases.Clear()
    $script:probeSuccess = $true
    Invoke-KeyOnlyApply $config
    if (($script:phases -join ',') -ne 'key,stage,key,probe,commit') { throw 'verified policy did not commit' }
    'POWERSHELL_WORKFLOW_TESTS_OK'
} finally { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
