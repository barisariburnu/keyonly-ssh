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
    $scanOutput = @(& $commands['ssh-keyscan'] @scanArgs 2>$null)
    if ($LASTEXITCODE -ne 0 -or $scanOutput.Count -eq 0) {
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
    if ($matches.Count -ne 1) {
        Remove-Item -LiteralPath $runtimeDir -Recurse -Force -ErrorAction SilentlyContinue
        throw (New-KeyOnlyTransportException 30 'Host key fingerprint output was invalid.')
    }
    $actual = $matches[0].Groups[1].Value
    if (-not [string]::Equals($actual, [string]$Config.KEYONLY_HOST_KEY_FINGERPRINT, [System.StringComparison]::Ordinal)) {
        Remove-Item -LiteralPath $runtimeDir -Recurse -Force -ErrorAction SilentlyContinue
        throw (New-KeyOnlyTransportException 30 'Host key fingerprint mismatch.')
    }

    Move-Item -LiteralPath $scanPath -Destination $knownHosts -Force
    return $knownHosts
}

function Get-KeyOnlyCommonSshArguments {
    param([hashtable]$Config, [string]$KnownHosts, [switch]$DisablePublicKey)
    if (-not (Test-Path -LiteralPath $KnownHosts -PathType Leaf)) {
        throw (New-KeyOnlyTransportException 30 'Verified known_hosts file does not exist.')
    }
    $arguments = @(
        '-p', [string]$Config.KEYONLY_PORT,
        '-i', [string]$Config.KEYONLY_PRIVATE_KEY_PATH,
        '-o', 'IdentitiesOnly=yes',
        '-o', 'StrictHostKeyChecking=yes',
        '-o', "UserKnownHostsFile=$KnownHosts",
        '-o', "ConnectTimeout=$($Config.KEYONLY_CONNECT_TIMEOUT_SECONDS)",
        '-o', 'BatchMode=yes'
    )
    if ($DisablePublicKey) {
        $arguments += @('-o', 'PubkeyAuthentication=no', '-o', 'IdentityAgent=none', '-o', 'PreferredAuthentications=password,keyboard-interactive')
    } else {
        $arguments += @('-o', 'PreferredAuthentications=publickey', '-o', 'PasswordAuthentication=no', '-o', 'KbdInteractiveAuthentication=no')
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
        [switch]$DisablePublicKey
    )
    $commands = Resolve-KeyOnlySshCommands
    [object[]]$arguments = @(Get-KeyOnlyCommonSshArguments -Config $Config -KnownHosts $KnownHosts -DisablePublicKey:$DisablePublicKey)
    if ($AllocateTty) { $arguments = @('-tt') + $arguments }
    $arguments += @((Get-KeyOnlyTarget -Config $Config), $Command)
    $output = @(& $commands['ssh'] @arguments 2>&1)
    if ($LASTEXITCODE -ne 0) { throw (New-KeyOnlyTransportException 40 'SSH command failed.') }
    return $output
}

function Copy-KeyOnlyToRemote {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][string]$KnownHosts,
        [Parameter(Mandatory)][string]$LocalPath,
        [Parameter(Mandatory)][string]$RemotePath
    )
    $commands = Resolve-KeyOnlySshCommands
    [object[]]$arguments = @(
        '-P', [string]$Config.KEYONLY_PORT,
        '-i', [string]$Config.KEYONLY_PRIVATE_KEY_PATH,
        '-o', 'IdentitiesOnly=yes',
        '-o', 'StrictHostKeyChecking=yes',
        '-o', "UserKnownHostsFile=$KnownHosts",
        '-o', "ConnectTimeout=$($Config.KEYONLY_CONNECT_TIMEOUT_SECONDS)",
        '-o', 'BatchMode=yes',
        '-o', 'PreferredAuthentications=publickey',
        '-o', 'PasswordAuthentication=no',
        '-o', 'KbdInteractiveAuthentication=no',
        $LocalPath,
        "$(Get-KeyOnlyTarget -Config $Config):$RemotePath"
    )
    $output = @(& $commands['scp'] @arguments 2>&1)
    if ($LASTEXITCODE -ne 0) { throw (New-KeyOnlyTransportException 40 'SCP upload failed.') }
    return $output
}
