#!/usr/bin/env bash
set -euo pipefail
PATH='/usr/sbin:/usr/bin:/sbin:/bin'
if ! declare -F keyonly_check_unconditional_policy >/dev/null; then
  # shellcheck source=lib/remote/policy-linux.sh
  source "${BASH_SOURCE[0]%/*}/policy-linux.sh"
fi

fail() { printf 'KeyOnly SSH verification: %s\n' "$2" >&2; exit "$1"; }

service=''
sshd_bin=''
seen_service=0
seen_bin=0
while (( $# > 0 )); do
  case "$1" in
    --service)
      (( $# >= 2 && seen_service == 0 )) || fail 20 'invalid --service argument'
      service="$2"; seen_service=1; shift 2 ;;
    --sshd-bin)
      (( $# >= 2 && seen_bin == 0 )) || fail 20 'invalid --sshd-bin argument'
      sshd_bin="$2"; seen_bin=1; shift 2 ;;
    *) fail 20 "unknown argument: $1" ;;
  esac
done
[[ "$service" == ssh.service || "$service" == sshd.service ]] || fail 20 'unsupported SSH service'
[[ "$sshd_bin" == /usr/sbin/sshd || "$sshd_bin" == /sbin/sshd ]] || fail 20 'unsupported sshd binary'

if [[ "${KEYONLY_TEST_MODE:-0}" == 1 ]]; then
  sshd_exec="${KEYONLY_TEST_BIN:?KEYONLY_TEST_BIN is required}/sshd"
  systemctl_exec="$KEYONLY_TEST_BIN/systemctl"
else
  (( EUID == 0 )) || fail 40 'root privileges are required'
  sshd_exec="$sshd_bin"
  systemctl_exec="$(command -v systemctl)" || fail 20 'systemctl was not found'
fi
[[ -x "$sshd_exec" && -x "$systemctl_exec" ]] || fail 20 'required target command is not executable'

"$sshd_exec" -t >/dev/null 2>&1 || fail 70 'sshd syntax validation failed'
keyonly_check_unconditional_policy "$sshd_exec" || fail 60 'conditional SSH policy requires manual review'
effective="$($sshd_exec -T 2>/dev/null)" || fail 70 'effective sshd settings could not be read'
value_for() { awk -v wanted="$1" '$1 == wanted { print $2; exit }' <<< "$effective"; }
pubkey="$(value_for pubkeyauthentication)"
password="$(value_for passwordauthentication)"
kbd="$(value_for kbdinteractiveauthentication)"
methods="$(value_for authenticationmethods)"
[[ "$pubkey" == yes && "$password" == no && "$kbd" == no && "$methods" == publickey ]] || fail 70 'effective SSH authentication is not public-key only'
active="$($systemctl_exec is-active "$service" 2>/dev/null)" || fail 70 'SSH service is not active'
[[ "$active" == active ]] || fail 70 'SSH service is not active'

printf '%s\n' \
  'VERIFY_STATUS=success' \
  'PUBKEY_AUTH=yes' \
  'PASSWORD_AUTH=no' \
  'KBD_INTERACTIVE_AUTH=no' \
  'AUTHENTICATION_METHODS=publickey' \
  'SERVICE_ACTIVE=active' \
  'SSHD_SYNTAX=ok'
