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

KEYONLY_ROOT="$ROOT"
keyonly_remote_command audit-linux.sh 1 --target-user operator
[[ "$KEYONLY_REMOTE_COMMAND" == "/usr/bin/sudo /usr/bin/env -i "* && "$KEYONLY_REMOTE_COMMAND" != *"\$HOME"* ]]

KEYONLY_CONFIG[KEYONLY_BACKUP_ROOT]='/root/keyonly-test-backups'
phase_log="$TMP/phases"
allow_password_probe=0
keyonly_prepare_workflow() { :; }
keyonly_audit_values() { KEYONLY_SERVICE=sshd.service; KEYONLY_SSHD_BIN=/sbin/sshd; }
keyonly_remote_token() { printf '0123456789ab\n'; }
keyonly_ssh() { printf 'key\n' >> "$phase_log"; }
keyonly_password_auth_rejected() {
  printf 'probe\n' >> "$phase_log"
  [[ "$allow_password_probe" == 1 ]]
}
keyonly_run_remote_script() {
  if [[ "$1" == apply-linux.sh && "${*: -2}" == '--transaction-id 0123456789ab' ]]; then
    printf 'stage\n' >> "$phase_log"
    printf 'BACKUP_ID=20261208-150000-a1b2c3\n'
  elif [[ "$1" == finish-linux.sh && "$4" == 0123456789ab ]]; then
    printf '%s\n' "$3" >> "$phase_log"
  else
    return 20
  fi
}
if keyonly_cmd_apply >/dev/null; then
  echo 'apply accepted a failing password probe' >&2
  exit 1
else
  [[ "$?" == 81 ]]
fi
[[ "$(cat "$phase_log")" == $'key\nstage\nkey\nprobe\nabort' ]]
: > "$phase_log"
allow_password_probe=1
keyonly_cmd_apply >/dev/null
[[ "$(cat "$phase_log")" == $'key\nstage\nkey\nprobe\ncommit' ]]
echo BASH_WORKFLOW_TESTS_OK
