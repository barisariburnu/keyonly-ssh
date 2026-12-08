#!/usr/bin/env bash
set -euo pipefail
PATH='/usr/sbin:/usr/bin:/sbin:/bin'
umask 077

if ! declare -F keyonly_finish_transaction >/dev/null; then
  # shellcheck source=lib/remote/transaction-linux.sh
  source "${BASH_SOURCE[0]%/*}/transaction-linux.sh"
fi

[[ "$#" == 2 && "$1" =~ ^(commit|abort)$ && "$2" =~ ^[0-9a-f]{12}$ ]] || exit 20
if [[ "${KEYONLY_TEST_MODE:-0}" == 1 ]]; then
  fs_root="${KEYONLY_TEST_ROOT:?}"
  systemctl_exec="${KEYONLY_TEST_BIN:?}/systemctl"
else
  (( EUID == 0 )) || exit 40
  fs_root=''
  systemctl_exec=/usr/bin/systemctl
fi

if ! keyonly_finish_transaction "$fs_root/run/keyonly-ssh" \
  "$fs_root/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" "$systemctl_exec" "$2" "$1"; then
  printf 'KeyOnly SSH: could not %s the pending policy. Check the server or use the retained backup.\n' "$1" >&2
  exit 70
fi
