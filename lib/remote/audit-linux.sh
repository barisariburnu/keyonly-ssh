#!/usr/bin/env bash
set -euo pipefail
PATH='/usr/sbin:/usr/bin:/sbin:/bin'
if ! declare -F keyonly_check_unconditional_policy >/dev/null; then
  # shellcheck source=lib/remote/policy-linux.sh
  source "${BASH_SOURCE[0]%/*}/policy-linux.sh"
fi

fail() {
  printf 'KeyOnly SSH audit: %s\n' "$2" >&2
  exit "$1"
}

target_user=''; for_rollback=0; require_live=0
while (( $# > 0 )); do
  case "$1" in
    --target-user)
      (( $# >= 2 )) || fail 20 'missing --target-user value'
      target_user="$2"
      shift 2
      ;;
    --for-rollback) for_rollback=1; shift ;;
    --require-live-service) require_live=1; shift ;;
    *) fail 20 "unknown argument: $1" ;;
  esac
done
[[ "$target_user" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || fail 20 'invalid target user'

test_mode="${KEYONLY_TEST_MODE:-0}"
if [[ "$test_mode" == 1 ]]; then
  test_root="${KEYONLY_TEST_ROOT:?KEYONLY_TEST_ROOT is required in test mode}"
  test_bin="${KEYONLY_TEST_BIN:?KEYONLY_TEST_BIN is required in test mode}"
  os_release="$test_root/etc/os-release"
  sshd_config="$test_root/etc/ssh/sshd_config"
  sshd_exec="$test_bin/sshd"
  systemctl_exec="$test_bin/systemctl"
  target_home="${KEYONLY_TEST_HOME:?KEYONLY_TEST_HOME is required in test mode}"
else
  (( EUID == 0 )) || fail 40 'root privileges are required'
  os_release='/etc/os-release'
  sshd_config='/etc/ssh/sshd_config'
  systemctl_exec="$(command -v systemctl)" || fail 20 'systemctl was not found'
  passwd_record="$(getent passwd "$target_user")" || fail 20 'target user does not exist'
  IFS=: read -r _ _ _ _ _ target_home _ <<< "$passwd_record"
fi

[[ -r "$os_release" ]] || fail 20 'os-release is not readable'
os_id="$(awk -F= '$1 == "ID" { value=$2; gsub(/^"|"$/, "", value); print value; exit }' "$os_release")"
case "$os_id" in
  ubuntu)
    target_os='ubuntu'
    service_name='ssh.service'
    sshd_bin='/usr/sbin/sshd'
    ;;
  rocky)
    target_os='rocky'
    service_name='sshd.service'
    sshd_bin='/sbin/sshd'
    ;;
  *) fail 60 "unsupported target OS: ${os_id:-unknown}" ;;
esac
if [[ "$test_mode" != 1 ]]; then
  sshd_exec="$sshd_bin"
fi
[[ -x "$sshd_exec" ]] || fail 20 'sshd binary is not executable'
[[ -x "$systemctl_exec" ]] || fail 20 'systemctl is not executable'
[[ -r "$sshd_config" ]] || fail 20 'sshd_config is not readable'

include_layout='unsupported'
if awk '
  /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
  tolower($1) == "match" { exit }
  tolower($1) == "include" && $2 == "/etc/ssh/sshd_config.d/*.conf" { found=1 }
  END { exit(found ? 0 : 1) }
' "$sshd_config"; then
  include_layout='supported'
fi

"$sshd_exec" -t >/dev/null 2>&1 || fail 50 'sshd syntax validation failed'
if (( for_rollback == 0 )); then
  if (( require_live == 1 )); then
    keyonly_check_live_service "$systemctl_exec" "$service_name" "$sshd_exec" || fail 60 'SSH listener or startup options require manual review'
  fi
  keyonly_check_unconditional_policy "$sshd_exec" || fail 60 'conditional SSH policy requires manual review'
fi
effective="$($sshd_exec -T 2>/dev/null)" || fail 50 'effective sshd configuration could not be read'
effective_value() {
  local name="$1"
  awk -v wanted="$name" '$1 == wanted { print $2; exit }' <<< "$effective"
}
pubkey_auth="$(effective_value pubkeyauthentication)"
password_auth="$(effective_value passwordauthentication)"
kbd_auth="$(effective_value kbdinteractiveauthentication)"
auth_methods="$(effective_value authenticationmethods)"
[[ -n "$pubkey_auth" && -n "$password_auth" && -n "$kbd_auth" && -n "$auth_methods" ]] || fail 50 'required effective settings were missing'

service_active="$($systemctl_exec is-active "$service_name" 2>/dev/null)" || fail 50 'SSH service is not active'
[[ "$service_active" == active ]] || fail 50 'SSH service is not active'

authorized_keys="$target_home/.ssh/authorized_keys"
authorized_count=0
fingerprints=''
if [[ -f "$authorized_keys" && ! -L "$authorized_keys" ]]; then
  while IFS= read -r key_line || [[ -n "$key_line" ]]; do
    [[ -z "$key_line" || "$key_line" =~ ^[[:space:]]*# ]] && continue
    authorized_count=$((authorized_count + 1))
  done < "$authorized_keys"
  if (( authorized_count > 0 )); then
    command -v ssh-keygen >/dev/null 2>&1 || fail 20 'ssh-keygen was not found'
    fingerprint_output="$(ssh-keygen -lf "$authorized_keys" 2>/dev/null)" || fail 20 'authorized key fingerprints could not be calculated'
    while IFS= read -r fingerprint_line; do
      fingerprint="$(awk '{print $2}' <<< "$fingerprint_line")"
      [[ "$fingerprint" =~ ^SHA256:[A-Za-z0-9+/]{43}=?$ ]] || fail 20 'invalid fingerprint output'
      fingerprints="${fingerprints:+$fingerprints,}$fingerprint"
    done <<< "$fingerprint_output"
  fi
elif [[ -e "$authorized_keys" ]]; then
  fail 20 'authorized_keys is not a regular file'
fi

printf '%s\n' \
  "TARGET_OS=$target_os" \
  "SERVICE_NAME=$service_name" \
  "SSHD_BIN=$sshd_bin" \
  'SERVICE_ACTIVE=active' \
  'SSHD_SYNTAX=ok' \
  "INCLUDE_LAYOUT=$include_layout" \
  "PUBKEY_AUTH=$pubkey_auth" \
  "PASSWORD_AUTH=$password_auth" \
  "KBD_INTERACTIVE_AUTH=$kbd_auth" \
  "AUTHENTICATION_METHODS=$auth_methods" \
  "AUTHORIZED_KEY_COUNT=$authorized_count" \
  "AUTHORIZED_KEY_FINGERPRINTS=$fingerprints"
