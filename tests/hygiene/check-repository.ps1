$ErrorActionPreference = 'Stop'

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$tracked = @(& git -c "safe.directory=$repo" -C $repo ls-files 2>$null)
if ($LASTEXITCODE -ne 0) {
    throw 'git ls-files failed: repository is not initialized'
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
