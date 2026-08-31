param([switch]$SkipContainers)
$ErrorActionPreference='Stop'; $root=(Resolve-Path "$PSScriptRoot\..").Path; Push-Location $root
try {
  & pwsh -NoProfile -File tests/powershell/DotEnv.Tests.ps1
  & pwsh -NoProfile -File tests/powershell/SshClient.Tests.ps1
  & pwsh -NoProfile -File tests/powershell/Workflow.Tests.ps1
  & pwsh -NoProfile -File tests/parity/check-cli-parity.ps1
  & pwsh -NoProfile -File tests/docs/check-doc-parity.ps1
  & pwsh -NoProfile -File tests/hygiene/check-repository.ps1
  $bash=if(Test-Path 'C:\Program Files\Git\bin\bash.exe'){'C:\Program Files\Git\bin\bash.exe'}else{(Get-Command bash).Source}
  foreach($test in @('tests/bash/test-dotenv.sh','tests/bash/test-ssh-client.sh','tests/bash/test-workflow.sh','tests/remote/test-audit.sh','tests/remote/test-install-key.sh','tests/remote/test-transaction.sh','tests/remote/test-backups.sh')){& $bash $test; if($LASTEXITCODE){throw "$test failed"}}
  if(-not $SkipContainers){& pwsh -NoProfile -File tests/integration/run-container-tests.ps1 -Cleanup}
  'ALL_TESTS_OK'
} finally {Pop-Location}
