param([switch]$Cleanup)
$ErrorActionPreference='Stop'; $root=(Resolve-Path "$PSScriptRoot\..\..").Path
$targets=@(@{Name='ubuntu';Tag='keyonly-ssh-test-ubuntu:local'},@{Name='rocky';Tag='keyonly-ssh-test-rocky:local'})
try { foreach($item in $targets){docker build -f (Join-Path $root "tests/integration/Dockerfile.$($item.Name)") -t $item.Tag $root; if($LASTEXITCODE){throw "build failed: $($item.Name)"}; docker run --rm $item.Tag; if($LASTEXITCODE){throw "test failed: $($item.Name)"}}; 'CONTAINER_TESTS_OK' }
finally { if($Cleanup){foreach($item in $targets){docker image rm -f $item.Tag 2>$null | Out-Null}} }
