$ErrorActionPreference = 'Stop'

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$tracked = @(& git -c "safe.directory=$repo" -C $repo ls-files 2>$null)
if ($LASTEXITCODE -ne 0) {
    throw 'git ls-files failed: repository is not initialized'
}

$trackedWithModes = @(& git -c "safe.directory=$repo" -C $repo ls-files --stage 2>$null)
if ($LASTEXITCODE -ne 0) {
    throw 'git ls-files --stage failed: repository is not initialized'
}

$requiredExecutables = @(
    'bin/keyonly-ssh.sh',
    'lib/remote/apply-linux.sh',
    'lib/remote/audit-linux.sh',
    'lib/remote/backup-linux.sh',
    'lib/remote/install-key-linux.sh',
    'lib/remote/rollback-linux.sh',
    'lib/remote/verify-linux.sh',
    'tests/integration/run-target.sh',
    'tests/run-all.sh'
)

foreach ($path in $requiredExecutables) {
    if (-not ($trackedWithModes | Where-Object { $_ -match "^100755 [0-9a-f]+ 0\t$([regex]::Escape($path))$" })) {
        throw "Required Linux executable is not tracked with mode 100755: $path"
    }
}

$forbiddenPaths = @(
    '(^|/)\.env($|\.)',
    '(^|/)\.codex/',
    '(^|/)\.agents/',
    '(^|/)work/',
    '(^|/)outputs/',
    '\.sock$',
    '\.pid$',
    '(^|/)reports?/',
    'bootstrap-transcript',
    'superpowers'
)

foreach ($path in $tracked) {
    if ($path -eq '.env.example') {
        continue
    }
    if ($forbiddenPaths | Where-Object { $path -match $_ }) {
        throw "Forbidden tracked path: $path"
    }
}

$privateMarker = '-----BEGIN (OPENSSH|RSA|EC|DSA) PRIVATE KEY-----'
foreach ($path in $tracked) {
    $full = Join-Path $repo $path
    if (Test-Path -LiteralPath $full -PathType Leaf) {
        $text = Get-Content -Raw -LiteralPath $full -ErrorAction SilentlyContinue
        if ($text -match $privateMarker) {
            throw "Private key marker in: $path"
        }
    }
}

'HYGIENE_OK'
