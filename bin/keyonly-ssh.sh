#!/usr/bin/env bash
set -euo pipefail
PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
BIN_DIR="${BASH_SOURCE[0]%/*}"
KEYONLY_ROOT="$(cd "$BIN_DIR/.." && pwd -P)"

schema() {
  printf '%s\n' '{"commands":["audit","install-key","apply","verify","harden","rollback","cleanup-backups"],"options":["--env-file","--yes","--backup-id","--json"],"configKeys":["KEYONLY_HOST","KEYONLY_PORT","KEYONLY_USER","KEYONLY_PRIVATE_KEY_PATH","KEYONLY_PUBLIC_KEY_PATH","KEYONLY_HOST_KEY_FINGERPRINT","KEYONLY_TARGET_OS","KEYONLY_SERVICE_NAME","KEYONLY_BACKUP_ROOT","KEYONLY_BACKUP_POLICY","KEYONLY_REQUIRE_PUBLICKEY_ONLY","KEYONLY_DISABLE_PASSWORD_AUTH","KEYONLY_DISABLE_KBD_INTERACTIVE","KEYONLY_REPORT_DIR","KEYONLY_CONNECT_TIMEOUT_SECONDS"],"exitCodes":{"0":"success","10":"configuration","20":"dependency","30":"host-fingerprint","40":"key-authentication","50":"privilege","60":"unsupported-layout","70":"service-health","80":"post-key-verification","81":"password-authentication","90":"rollback"}}'
}
usage() { printf 'Usage: keyonly-ssh <audit|install-key|apply|verify|harden|rollback|cleanup-backups> [--env-file PATH] [--yes] [--backup-id ID] [--json]\n'; }

if [[ " $* " == *' --json-schema '* ]]; then schema; exit 0; fi
if (( $# == 0 )) || [[ "${1:-}" == --help || "${1:-}" == -h ]]; then usage; exit 0; fi
command_name="$1"; shift
case "$command_name" in audit|install-key|apply|verify|harden|rollback|cleanup-backups) ;; *) usage >&2; exit 10 ;; esac
env_file='.env'; backup_id=''; KEYONLY_ASSUME_YES=0; KEYONLY_JSON=0
declare -A seen=()
while (( $# > 0 )); do
  case "$1" in
    --env-file|--backup-id)
      option="$1"; (( $# >= 2 )) || exit 10; [[ -z "${seen[$option]+x}" ]] || exit 10; seen[$option]=1
      [[ "$option" == --env-file ]] && env_file="$2" || backup_id="$2"; shift 2 ;;
    --yes|--json)
      [[ -z "${seen[$1]+x}" ]] || exit 10; seen[$1]=1
      [[ "$1" == --yes ]] && KEYONLY_ASSUME_YES=1 || KEYONLY_JSON=1; shift ;;
    --help) usage; exit 0 ;;
    *) exit 10 ;;
  esac
done
if [[ "$command_name" == rollback ]]; then [[ "$backup_id" =~ ^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$ ]] || exit 10
else [[ -z "$backup_id" ]] || exit 10; fi

source "$KEYONLY_ROOT/lib/bash/dotenv.sh"
source "$KEYONLY_ROOT/lib/bash/ssh-client.sh"
source "$KEYONLY_ROOT/lib/bash/workflow.sh"
load_keyonly_env "$env_file" || exit 10
KEYONLY_RUNTIME_DIR=''
export KEYONLY_ROOT KEYONLY_ASSUME_YES KEYONLY_JSON

case "$command_name" in
  audit) keyonly_cmd_audit ;;
  install-key) keyonly_cmd_install_key ;;
  apply) keyonly_cmd_apply ;;
  verify) keyonly_cmd_verify ;;
  harden) keyonly_cmd_harden ;;
  rollback) keyonly_cmd_rollback "$backup_id" ;;
  cleanup-backups) keyonly_cmd_cleanup_backups ;;
esac
