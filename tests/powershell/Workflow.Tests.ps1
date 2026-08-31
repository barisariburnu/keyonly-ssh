$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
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
    'POWERSHELL_WORKFLOW_TESTS_OK'
} finally { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
