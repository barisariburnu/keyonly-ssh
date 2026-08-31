#!/usr/bin/env bash
set -euo pipefail
PATH="/usr/bin:/bin:$PATH"
TEST_DIR="${BASH_SOURCE[0]%/*}"; ROOT="$(cd "$TEST_DIR/../.." && pwd -P)"; TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
source "$ROOT/lib/bash/workflow.sh"
declare -Ag KEYONLY_CONFIG=(
  [KEYONLY_HOST]='example.test' [KEYONLY_PORT]='22' [KEYONLY_USER]='operator'
  [KEYONLY_HOST_KEY_FINGERPRINT]='SHA256:IkQdFaywP29Ky/qMCXR2RnUGC6HzGOF0CzogHC/wAlA'
  [KEYONLY_REPORT_DIR]="$TMP/reports" [KEYONLY_REQUIRE_PUBLICKEY_ONLY]='true'
  [KEYONLY_DISABLE_PASSWORD_AUTH]='true' [KEYONLY_DISABLE_KBD_INTERACTIVE]='true'
)
KEYONLY_PUBLIC_FINGERPRINT='SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
output="$(keyonly_write_report audit success 'VERIFY_STATUS=success')"
grep -q 'KeyOnly SSH: audit (success)' <<< "$output"
grep -q '^TOOL=KeyOnly SSH$' "$TMP"/reports/*.txt
if keyonly_write_report audit success 'password=forbidden' >/dev/null 2>&1; then
  echo 'unsafe report content unexpectedly accepted' >&2; exit 1
fi
for function_name in keyonly_cmd_audit keyonly_cmd_install_key keyonly_cmd_apply keyonly_cmd_verify keyonly_cmd_harden keyonly_cmd_rollback keyonly_cmd_cleanup_backups; do
  declare -F "$function_name" >/dev/null
done
echo BASH_WORKFLOW_TESTS_OK
