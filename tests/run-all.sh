#!/usr/bin/env bash
set -euo pipefail
PATH="/usr/bin:/bin:$PATH"
ROOT="$(cd "${BASH_SOURCE[0]%/*}/.." && pwd -P)"; cd "$ROOT"
for test in tests/bash/test-dotenv.sh tests/bash/test-ssh-client.sh tests/bash/test-workflow.sh tests/remote/test-audit.sh tests/remote/test-install-key.sh tests/remote/test-transaction.sh tests/remote/test-backups.sh; do bash "$test"; done
if command -v pwsh >/dev/null; then pwsh -NoProfile -File tests/parity/check-cli-parity.ps1; pwsh -NoProfile -File tests/docs/check-doc-parity.ps1; pwsh -NoProfile -File tests/hygiene/check-repository.ps1; fi
if [[ "${1:-}" != --skip-containers ]]; then pwsh -NoProfile -File tests/integration/run-container-tests.ps1 -Cleanup; fi
echo ALL_TESTS_OK
