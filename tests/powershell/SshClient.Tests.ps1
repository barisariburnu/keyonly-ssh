$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ('keyonly-ssh-test-' + [guid]::NewGuid().ToString('N'))
$fakeBin = Join-Path $temp 'fake bin'
$reportDir = Join-Path $temp 'reports'
$fakeLog = Join-Path $temp 'argv.log'
New-Item -ItemType Directory -Path $fakeBin, $reportDir -Force | Out-Null
$oldPath = $env:PATH
$env:KEYONLY_FAKE_LOG = $fakeLog

try {
    $fingerprint = 'SHA256:IkQdFaywP29Ky/qMCXR2RnUGC6HzGOF0CzogHC/wAlA'
    Set-Content -LiteralPath (Join-Path $fakeBin 'ssh-keyscan.cmd') -Encoding Ascii -Value @'
@echo off
echo ssh-keyscan %*>>"%KEYONLY_FAKE_LOG%"
echo # example.test:2222 SSH-2.0-OpenSSH_TEST 1>&2
echo [example.test]:2222 ssh-ed25519 AAAATESTKEY
exit /b 0
'@
    Set-Content -LiteralPath (Join-Path $fakeBin 'ssh-keygen.cmd') -Encoding Ascii -Value @"
@echo off
echo ssh-keygen %*>>"%KEYONLY_FAKE_LOG%"
echo 256 $fingerprint example.test (ED25519)
exit /b 0
"@
    foreach ($name in @('ssh', 'scp')) {
        Set-Content -LiteralPath (Join-Path $fakeBin "$name.cmd") -Encoding Ascii -Value @"
@echo off
echo $name %*>>"%KEYONLY_FAKE_LOG%"
exit /b 0
"@
    }

    $env:PATH = "$fakeBin;$env:SystemRoot\System32"
    . (Join-Path $root 'lib\powershell\SshClient.ps1')
    $config = @{
        KEYONLY_HOST = 'example.test'
        KEYONLY_PORT = 2222
        KEYONLY_USER = 'operator'
        KEYONLY_PRIVATE_KEY_PATH = Join-Path $root 'tests\fixtures\files\client key'
        KEYONLY_PUBLIC_KEY_PATH = Join-Path $root 'tests\fixtures\files\client key.pub'
        KEYONLY_HOST_KEY_FINGERPRINT = $fingerprint
        KEYONLY_REPORT_DIR = $reportDir
        KEYONLY_CONNECT_TIMEOUT_SECONDS = 7
    }

    $knownHosts = New-KeyOnlyKnownHosts -Config $config
    if ($config -isnot [hashtable]) { throw "config type changed to $($config.GetType().FullName)" }
    if ($knownHosts -isnot [string]) { throw "known_hosts type was $($knownHosts.GetType().FullName): $knownHosts" }
    if (-not (Test-Path -LiteralPath $knownHosts -PathType Leaf)) { throw 'known_hosts was not created' }
    Invoke-KeyOnlySsh -Config $config -KnownHosts $knownHosts -Command 'printf PRECHECK_OK'
    Copy-KeyOnlyToRemote -Config $config -KnownHosts $knownHosts -LocalPath $config.KEYONLY_PUBLIC_KEY_PATH -RemotePath '/tmp/key with spaces.pub'

    $log = Get-Content -Raw -LiteralPath $fakeLog
    if ([regex]::Matches($log, '(?m)^(ssh|scp) .*?-F .*?GlobalKnownHostsFile=none .*?ControlPath=none .*?HostKeyAlgorithms=ssh-ed25519').Count -ne 2) {
        throw 'SSH and SCP did not isolate host trust and disable connection sharing'
    }
    foreach ($needle in @('ssh-keyscan -p 2222 -T 7 -t ed25519 example.test', 'StrictHostKeyChecking=yes', 'IdentitiesOnly=yes', 'BatchMode=yes', 'PreferredAuthentications=publickey', 'PasswordAuthentication=no', 'client key', '/tmp/key with spaces.pub')) {
        if (-not $log.Contains($needle)) { throw "missing recorded argument: $needle" }
    }

    $config.KEYONLY_HOST = '2001:db8::10'
    Invoke-KeyOnlySsh -Config $config -KnownHosts $knownHosts -Command 'true'
    $log = Get-Content -Raw -LiteralPath $fakeLog
    if (-not $log.Contains('operator@[2001:db8::10]')) { throw 'IPv6 target was not bracketed' }

    $config.KEYONLY_HOST_KEY_FINGERPRINT = 'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    try {
        New-KeyOnlyKnownHosts -Config $config | Out-Null
        throw 'fingerprint mismatch unexpectedly accepted'
    } catch {
        if ($_.Exception.Message -eq 'fingerprint mismatch unexpectedly accepted') { throw }
        if ($_.Exception.Data['ExitCode'] -ne 30) { throw 'fingerprint mismatch did not map to exit 30' }
    }

    $missingBin = Join-Path $temp 'missing'
    New-Item -ItemType Directory -Path $missingBin | Out-Null
    Copy-Item -LiteralPath (Join-Path $fakeBin 'ssh.cmd'), (Join-Path $fakeBin 'ssh-keyscan.cmd'), (Join-Path $fakeBin 'ssh-keygen.cmd') -Destination $missingBin
    $env:PATH = $missingBin
    try {
        New-KeyOnlyKnownHosts -Config $config | Out-Null
        throw 'missing scp unexpectedly accepted'
    } catch {
        if ($_.Exception.Message -eq 'missing scp unexpectedly accepted') { throw }
        if ($_.Exception.Data['ExitCode'] -ne 20) { throw 'missing dependency did not map to exit 20' }
    }

    'POWERSHELL_SSH_CLIENT_TESTS_OK'
} finally {
    $env:PATH = $oldPath
    Remove-Item Env:KEYONLY_FAKE_LOG -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
