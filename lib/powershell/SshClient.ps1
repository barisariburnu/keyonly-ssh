function New-KeyOnlyTransportException {
    param([int]$ExitCode, [string]$Message)
    $exception = [System.InvalidOperationException]::new($Message)
    $exception.Data['ExitCode'] = $ExitCode
    return $exception
}

function Resolve-KeyOnlySshCommands {
    $commands = @{}
    foreach ($name in @('ssh', 'scp', 'ssh-keyscan', 'ssh-keygen')) {
        $command = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $command) { throw (New-KeyOnlyTransportException 20 "Required command not found: $name") }
        $commands[$name] = $command.Source
    }
    return $commands
}

function Get-KeyOnlyTarget {
    param([hashtable]$Config)
    $hostName = [string]$Config.KEYONLY_HOST
    if ($hostName.Contains(':') -and -not $hostName.StartsWith('[')) { $hostName = "[$hostName]" }
    return "$($Config.KEYONLY_USER)@$hostName"
}

function Protect-KeyOnlyRuntimeDirectory {
    param([Parameter(Mandatory)][string]$Path)
    if ($env:OS -ne 'Windows_NT') { return }
    try {
        $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $security = [System.Security.AccessControl.DirectorySecurity]::new()
        $security.SetOwner($identity.User)
        $security.SetAccessRuleProtection($true, $false)
        $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
        $inheritance = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
        $propagation = [System.Security.AccessControl.PropagationFlags]::None
        $allow = [System.Security.AccessControl.AccessControlType]::Allow
        $rule = [System.Security.AccessControl.FileSystemAccessRule]::new($identity.User, $rights, $inheritance, $propagation, $allow)
        $security.AddAccessRule($rule)
        Set-Acl -LiteralPath $Path -AclObject $security -ErrorAction Stop
    } catch {
        throw (New-KeyOnlyTransportException 20 'Could not protect the runtime directory ACL.')
    }
}

function New-KeyOnlyKnownHosts {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Config)

    $commands = Resolve-KeyOnlySshCommands
    $reportDir = [System.IO.Path]::GetFullPath([string]$Config.KEYONLY_REPORT_DIR)
    New-Item -ItemType Directory -Path $reportDir -Force | Out-Null
    $runtimeDir = Join-Path $reportDir ('.runtime.' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $runtimeDir | Out-Null
    Protect-KeyOnlyRuntimeDirectory -Path $runtimeDir
    $scanPath = Join-Path $runtimeDir 'known_hosts.scan'
    $knownHosts = Join-Path $runtimeDir 'known_hosts'

    $scanArgs = @('-p', [string]$Config.KEYONLY_PORT, '-T', [string]$Config.KEYONLY_CONNECT_TIMEOUT_SECONDS, '-t', 'ed25519', [string]$Config.KEYONLY_HOST)
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        # Windows PowerShell 5.1 promotes native stderr to a terminating
        # NativeCommandError when ErrorActionPreference is Stop. ssh-keyscan
        # writes its informational SSH banner to stderr even when it succeeds.
        $ErrorActionPreference = 'Continue'
        $scanOutput = @(& $commands['ssh-keyscan'] @scanArgs 2>$null)
        $scanExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    if ($scanExitCode -ne 0 -or $scanOutput.Count -eq 0) {
        Remove-Item -LiteralPath $runtimeDir -Recurse -Force -ErrorAction SilentlyContinue
        throw (New-KeyOnlyTransportException 30 'Host key could not be collected.')
    }
    [System.IO.File]::WriteAllLines($scanPath, [string[]]$scanOutput, [System.Text.UTF8Encoding]::new($false))

    $fingerprintOutput = @(& $commands['ssh-keygen'] -lf $scanPath 2>$null)
    if ($LASTEXITCODE -ne 0) {
        Remove-Item -LiteralPath $runtimeDir -Recurse -Force -ErrorAction SilentlyContinue
        throw (New-KeyOnlyTransportException 30 'Host key fingerprint could not be calculated.')
    }
    $matches = [regex]::Matches(($fingerprintOutput -join "`n"), '(?<!\S)(SHA256:[A-Za-z0-9+/]{43}=?)(?=\s|$)')
    if ($matches.Count -lt 1) {
        Remove-Item -LiteralPath $runtimeDir -Recurse -Force -ErrorAction SilentlyContinue
        throw (New-KeyOnlyTransportException 30 'Host key fingerprint output was invalid.')
    }
    $fingerprints = @($matches | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
    if ($fingerprints.Count -ne 1) {
        Remove-Item -LiteralPath $runtimeDir -Recurse -Force -ErrorAction SilentlyContinue
        throw (New-KeyOnlyTransportException 30 'Host key scan returned conflicting fingerprints.')
    }
    $actual = $fingerprints[0]
    if (-not [string]::Equals($actual, [string]$Config.KEYONLY_HOST_KEY_FINGERPRINT, [System.StringComparison]::Ordinal)) {
        Remove-Item -LiteralPath $runtimeDir -Recurse -Force -ErrorAction SilentlyContinue
        throw (New-KeyOnlyTransportException 30 'Host key fingerprint mismatch.')
    }

    Move-Item -LiteralPath $scanPath -Destination $knownHosts -Force
    $configPath = $knownHosts + '.conf'
    $knownHostsOption = $knownHosts
    if ($env:OS -eq 'Windows_NT') { $knownHostsOption = $knownHostsOption.Replace('\', '/') }
    if ($knownHostsOption -match '[\r\n]|\$\{') {
        throw (New-KeyOnlyTransportException 20 'Runtime path cannot be represented in SSH configuration.')
    }
    $knownHostsOption = $knownHostsOption.Replace('\', '\\').Replace('"', '\"').Replace('%', '%%')
    [System.IO.File]::WriteAllText($configPath, ('UserKnownHostsFile "{0}"' -f $knownHostsOption) + "`n", [System.Text.UTF8Encoding]::new($false))
    return $knownHosts
}

function Get-KeyOnlyCommonSshArguments {
    param([hashtable]$Config, [string]$KnownHosts, [switch]$DisablePublicKey, [switch]$AllowPassword, [switch]$Scp)
    if (-not (Test-Path -LiteralPath $KnownHosts -PathType Leaf) -or -not (Test-Path -LiteralPath ($KnownHosts + '.conf') -PathType Leaf)) {
        throw (New-KeyOnlyTransportException 30 'Verified known_hosts file does not exist.')
    }
    $portFlag = if ($Scp) { '-P' } else { '-p' }
    $arguments = @(
        '-F', ($KnownHosts + '.conf'),
        $portFlag, [string]$Config.KEYONLY_PORT,
        '-i', [string]$Config.KEYONLY_PRIVATE_KEY_PATH,
        '-o', 'IdentitiesOnly=yes',
        '-o', 'StrictHostKeyChecking=yes',
        '-o', 'GlobalKnownHostsFile=none',
        '-o', 'ControlPath=none',
        '-o', 'HostKeyAlgorithms=ssh-ed25519',
        '-o', 'VerifyHostKeyDNS=no',
        '-o', 'UpdateHostKeys=no',
        '-o', "ConnectTimeout=$($Config.KEYONLY_CONNECT_TIMEOUT_SECONDS)"
    )
    if ($DisablePublicKey) {
        $arguments += @('-o', 'BatchMode=yes', '-o', 'PubkeyAuthentication=no', '-o', 'IdentityAgent=none', '-o', 'PreferredAuthentications=password,keyboard-interactive')
    } elseif ($AllowPassword) {
        $arguments += @('-o', 'BatchMode=no', '-o', 'PreferredAuthentications=publickey,password,keyboard-interactive')
    } else {
        $arguments += @('-o', 'BatchMode=yes', '-o', 'PreferredAuthentications=publickey', '-o', 'PasswordAuthentication=no', '-o', 'KbdInteractiveAuthentication=no')
    }
    return ,$arguments
}

function Invoke-KeyOnlySsh {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][string]$KnownHosts,
        [Parameter(Mandatory)][string]$Command,
        [switch]$AllocateTty,
        [switch]$DisablePublicKey,
        [switch]$AllowPassword,
        [switch]$PreserveExitCode
    )
    $commands = Resolve-KeyOnlySshCommands
    [object[]]$arguments = @(Get-KeyOnlyCommonSshArguments -Config $Config -KnownHosts $KnownHosts -DisablePublicKey:$DisablePublicKey -AllowPassword:$AllowPassword)
    if ($AllocateTty) { $arguments = @('-tt') + $arguments }
    $arguments += @((Get-KeyOnlyTarget -Config $Config), $Command)
    $output = @(& $commands['ssh'] @arguments 2>&1)
    if ($LASTEXITCODE -ne 0) {
        $status = $LASTEXITCODE
        $mapped = if ($PreserveExitCode -and $status -in @(20,30,40,50,60,70,80,81,90)) { $status } elseif ($AllocateTty -and $status -eq 1) { 50 } else { 40 }
        throw (New-KeyOnlyTransportException $mapped 'SSH command failed.')
    }
    return $output
}

function Copy-KeyOnlyToRemote {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][string]$KnownHosts,
        [Parameter(Mandatory)][string]$LocalPath,
        [Parameter(Mandatory)][string]$RemotePath,
        [switch]$AllowPassword
    )
    $commands = Resolve-KeyOnlySshCommands
    [object[]]$arguments = @(Get-KeyOnlyCommonSshArguments -Config $Config -KnownHosts $KnownHosts -AllowPassword:$AllowPassword -Scp)
    $arguments += @($LocalPath, "$(Get-KeyOnlyTarget -Config $Config):$RemotePath")
    $output = @(& $commands['scp'] @arguments 2>&1)
    if ($LASTEXITCODE -ne 0) { throw (New-KeyOnlyTransportException 40 'SCP upload failed.') }
    return $output
}

function Test-KeyOnlyPasswordRejected {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Config, [Parameter(Mandatory)][string]$KnownHosts)
    $commands = Resolve-KeyOnlySshCommands
    [object[]]$arguments = @(Get-KeyOnlyCommonSshArguments -Config $Config -KnownHosts $KnownHosts -DisablePublicKey)
    $arguments += @((Get-KeyOnlyTarget -Config $Config), 'true')
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    $output = @(& $commands['ssh'] @arguments 2>&1)
    $status = $LASTEXITCODE
    if ($status -ne 255 -or ([string]($output | Select-Object -Last 1) -cnotmatch ': Permission denied \(publickey\)\.\r?$')) {
        throw (New-KeyOnlyTransportException 81 'Password-only authentication was not conclusively rejected.')
    }
    return $true
}
