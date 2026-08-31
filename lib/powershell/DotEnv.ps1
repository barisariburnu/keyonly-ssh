$script:KeyOnlyAllowedKeys = @(
    'KEYONLY_HOST', 'KEYONLY_PORT', 'KEYONLY_USER',
    'KEYONLY_PRIVATE_KEY_PATH', 'KEYONLY_PUBLIC_KEY_PATH',
    'KEYONLY_HOST_KEY_FINGERPRINT', 'KEYONLY_TARGET_OS',
    'KEYONLY_SERVICE_NAME', 'KEYONLY_BACKUP_ROOT',
    'KEYONLY_BACKUP_POLICY', 'KEYONLY_REQUIRE_PUBLICKEY_ONLY',
    'KEYONLY_DISABLE_PASSWORD_AUTH', 'KEYONLY_DISABLE_KBD_INTERACTIVE',
    'KEYONLY_REPORT_DIR', 'KEYONLY_CONNECT_TIMEOUT_SECONDS'
)

function New-KeyOnlyConfigError {
    param([string]$Message)
    $exception = [System.ArgumentException]::new($Message)
    $exception.Data['ExitCode'] = 10
    return $exception
}

function ConvertFrom-KeyOnlyLiteral {
    param([string]$Value)
    if ($Value -cmatch '^(".*"|''.*'')$') {
        return $Value.Substring(1, $Value.Length - 2)
    }
    if ($Value.StartsWith('"') -or $Value.EndsWith('"') -or $Value.StartsWith("'") -or $Value.EndsWith("'")) {
        throw (New-KeyOnlyConfigError 'Unbalanced dotenv quotes')
    }
    return $Value
}

function Set-KeyOnlyDefaults {
    param([hashtable]$Config)
    $defaults = @{
        KEYONLY_PORT = '22'
        KEYONLY_TARGET_OS = 'auto'
        KEYONLY_SERVICE_NAME = 'auto'
        KEYONLY_BACKUP_ROOT = '/root/keyonly-ssh-backups'
        KEYONLY_BACKUP_POLICY = 'keep'
        KEYONLY_REQUIRE_PUBLICKEY_ONLY = 'true'
        KEYONLY_DISABLE_PASSWORD_AUTH = 'true'
        KEYONLY_DISABLE_KBD_INTERACTIVE = 'true'
        KEYONLY_REPORT_DIR = '.keyonly-ssh/reports'
        KEYONLY_CONNECT_TIMEOUT_SECONDS = '10'
    }
    foreach ($entry in $defaults.GetEnumerator()) {
        if (-not $Config.ContainsKey($entry.Key) -or [string]::IsNullOrEmpty([string]$Config[$entry.Key])) {
            $Config[$entry.Key] = $entry.Value
        }
    }
}

function Test-KeyOnlyConfig {
    param([hashtable]$Config, [string]$BaseDirectory)
    foreach ($required in @('KEYONLY_HOST','KEYONLY_USER','KEYONLY_PRIVATE_KEY_PATH','KEYONLY_PUBLIC_KEY_PATH','KEYONLY_HOST_KEY_FINGERPRINT')) {
        if (-not $Config.ContainsKey($required) -or [string]::IsNullOrWhiteSpace([string]$Config[$required])) {
            throw (New-KeyOnlyConfigError "Missing required key: $required")
        }
    }
    $port = 0
    if (-not [int]::TryParse([string]$Config.KEYONLY_PORT, [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
        throw (New-KeyOnlyConfigError 'KEYONLY_PORT must be between 1 and 65535')
    }
    $timeout = 0
    if (-not [int]::TryParse([string]$Config.KEYONLY_CONNECT_TIMEOUT_SECONDS, [ref]$timeout) -or $timeout -lt 1 -or $timeout -gt 120) {
        throw (New-KeyOnlyConfigError 'KEYONLY_CONNECT_TIMEOUT_SECONDS must be between 1 and 120')
    }
    if ([string]$Config.KEYONLY_USER -cnotmatch '^[a-z_][a-z0-9_-]{0,31}$') { throw (New-KeyOnlyConfigError 'Invalid KEYONLY_USER') }
    if ([string]$Config.KEYONLY_HOST -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._:-]*$') { throw (New-KeyOnlyConfigError 'Invalid KEYONLY_HOST') }
    if ([string]$Config.KEYONLY_HOST_KEY_FINGERPRINT -cnotmatch '^SHA256:[A-Za-z0-9+/]{43}=?$') { throw (New-KeyOnlyConfigError 'Invalid host fingerprint') }
    if ([string]$Config.KEYONLY_TARGET_OS -notin @('auto','ubuntu','rocky')) { throw (New-KeyOnlyConfigError 'Invalid target OS') }
    if ([string]$Config.KEYONLY_SERVICE_NAME -notin @('auto','ssh','sshd')) { throw (New-KeyOnlyConfigError 'Invalid service name') }
    if ([string]$Config.KEYONLY_BACKUP_POLICY -notin @('keep','delete-on-success','retain-latest')) { throw (New-KeyOnlyConfigError 'Invalid backup policy') }
    if ([string]$Config.KEYONLY_BACKUP_ROOT -cnotmatch '^/root/.+' -or [string]$Config.KEYONLY_BACKUP_ROOT -eq '/root/') { throw (New-KeyOnlyConfigError 'Backup root must be below /root') }
    foreach ($booleanKey in @('KEYONLY_REQUIRE_PUBLICKEY_ONLY','KEYONLY_DISABLE_PASSWORD_AUTH','KEYONLY_DISABLE_KBD_INTERACTIVE')) {
        if ([string]$Config[$booleanKey] -notin @('true','false')) { throw (New-KeyOnlyConfigError "Invalid boolean: $booleanKey") }
        $Config[$booleanKey] = ([string]$Config[$booleanKey] -eq 'true')
    }
    foreach ($pathKey in @('KEYONLY_PRIVATE_KEY_PATH','KEYONLY_PUBLIC_KEY_PATH')) {
        $value = [string]$Config[$pathKey]
        if ($value.StartsWith('~/') -or $value.StartsWith('~\')) {
            $value = Join-Path $HOME $value.Substring(2)
        }
        elseif (-not [System.IO.Path]::IsPathRooted($value)) {
            $value = Join-Path $BaseDirectory $value
        }
        $value = [System.IO.Path]::GetFullPath($value)
        $Config[$pathKey] = $value
        if (-not (Test-Path -LiteralPath $value -PathType Leaf)) { throw (New-KeyOnlyConfigError "Missing key file: $pathKey") }
    }
    $Config.KEYONLY_PORT = $port
    $Config.KEYONLY_CONNECT_TIMEOUT_SECONDS = $timeout
}

function Import-KeyOnlyEnv {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw (New-KeyOnlyConfigError "Dotenv file not found: $Path") }
    $config = @{}
    foreach ($rawLine in Get-Content -LiteralPath $Path) {
        if ($rawLine -cmatch '^\s*$' -or $rawLine -cmatch '^\s*#') { continue }
        if ($rawLine -cnotmatch '^(?<key>[A-Z0-9_]+)=(?<value>.*)$') { throw (New-KeyOnlyConfigError 'Invalid dotenv assignment') }
        $key = $Matches.key
        $value = $Matches.value
        if ($key -notin $script:KeyOnlyAllowedKeys) { throw (New-KeyOnlyConfigError "Unknown key: $key") }
        if ($config.ContainsKey($key)) { throw (New-KeyOnlyConfigError "Duplicate key: $key") }
        if ($value.Contains('$(') -or $value.Contains('`') -or $value.Contains('${')) { throw (New-KeyOnlyConfigError 'Executable dotenv syntax is forbidden') }
        $config[$key] = ConvertFrom-KeyOnlyLiteral -Value $value
    }
    Set-KeyOnlyDefaults -Config $config
    $baseDirectory = Split-Path -Parent (Resolve-Path -LiteralPath $Path).Path
    Test-KeyOnlyConfig -Config $config -BaseDirectory $baseDirectory
    return $config
}
