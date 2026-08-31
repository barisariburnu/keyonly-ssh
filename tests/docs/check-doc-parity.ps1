$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$pairs = @(
    @('README.md','README.tr.md'), @('docs/configuration.md','docs/configuration.tr.md'),
    @('docs/usage.md','docs/usage.tr.md'), @('docs/security.md','docs/security.tr.md'),
    @('docs/troubleshooting.md','docs/troubleshooting.tr.md'), @('docs/architecture.md','docs/architecture.tr.md')
)
foreach ($pair in $pairs) { foreach ($file in $pair) { if (-not (Test-Path (Join-Path $root $file))) { throw "missing document: $file" } } }
$commands = @('audit','install-key','apply','verify','harden','rollback','cleanup-backups')
foreach ($readme in @('README.md','README.tr.md')) { $text=Get-Content -Raw (Join-Path $root $readme); foreach($item in $commands){if(-not $text.Contains($item)){throw "$readme missing $item"}} }
$keys = @('KEYONLY_HOST','KEYONLY_PORT','KEYONLY_USER','KEYONLY_PRIVATE_KEY_PATH','KEYONLY_PUBLIC_KEY_PATH','KEYONLY_HOST_KEY_FINGERPRINT','KEYONLY_TARGET_OS','KEYONLY_SERVICE_NAME','KEYONLY_BACKUP_ROOT','KEYONLY_BACKUP_POLICY','KEYONLY_REQUIRE_PUBLICKEY_ONLY','KEYONLY_DISABLE_PASSWORD_AUTH','KEYONLY_DISABLE_KBD_INTERACTIVE','KEYONLY_REPORT_DIR','KEYONLY_CONNECT_TIMEOUT_SECONDS')
foreach ($doc in @('docs/configuration.md','docs/configuration.tr.md')) { $text=Get-Content -Raw (Join-Path $root $doc); foreach($item in $keys){if(-not $text.Contains($item)){throw "$doc missing $item"}} }
foreach ($doc in @('docs/troubleshooting.md','docs/troubleshooting.tr.md')) { $text=Get-Content -Raw (Join-Path $root $doc); foreach($code in @(10,20,30,40,50,60,70,80,81,90)){if($text -notmatch "(?m)\|\s*``?$code``?\s*\|"){throw "$doc missing exit $code"}} }
$all = ($pairs | ForEach-Object { $_ } | ForEach-Object { Get-Content -Raw (Join-Path $root $_) }) -join "`n"
if ($all -match '-----BEGIN (OPENSSH|RSA|EC|DSA) PRIVATE KEY-----|AAAAC3NzaC1|password\s*=|passphrase\s*=') { throw 'documentation contains secret-like material' }
'DOC_PARITY_OK'
