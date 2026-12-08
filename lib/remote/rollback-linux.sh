#!/usr/bin/env bash
set -euo pipefail
PATH='/usr/sbin:/usr/bin:/sbin:/bin'
if ! declare -F keyonly_transaction_lock >/dev/null; then
  # shellcheck source=lib/remote/transaction-linux.sh
  source "${BASH_SOURCE[0]%/*}/transaction-linux.sh"
fi
umask 077

fail() { printf 'KeyOnly SSH rollback: %s\n' "$2" >&2; exit "$1"; }
valid_backup_root() {
  [[ "$1" =~ ^/root(/[A-Za-z0-9._-]+)+$ ]] || return 1
  [[ "$1" != *'/.' && "$1" != *'/..' && "$1" != *'/./'* && "$1" != *'/../'* ]]
}
valid_relative() {
  [[ "$1" == 'etc/ssh/sshd_config' || "$1" =~ ^etc/ssh/sshd_config\.d/[A-Za-z0-9._-]+\.conf$ ]]
}

service=''; sshd_bin=''; backup_root_arg=''; backup_id=''
declare -A seen=()
while (( $# > 0 )); do
  case "$1" in
    --service|--sshd-bin|--backup-root|--backup-id)
      key="$1"; (( $# >= 2 )) || fail 20 "missing value for $key"
      [[ -z "${seen[$key]+x}" ]] || fail 20 "duplicate argument: $key"
      seen[$key]=1
      case "$key" in
        --service) service="$2" ;; --sshd-bin) sshd_bin="$2" ;;
        --backup-root) backup_root_arg="$2" ;; --backup-id) backup_id="$2" ;;
      esac
      shift 2 ;;
    *) fail 20 "unknown argument: $1" ;;
  esac
done
[[ "$service" == ssh.service || "$service" == sshd.service ]] || fail 20 'unsupported SSH service'
[[ "$sshd_bin" == /usr/sbin/sshd || "$sshd_bin" == /sbin/sshd ]] || fail 20 'unsupported sshd binary'
valid_backup_root "$backup_root_arg" || fail 20 'invalid backup root'
[[ "$backup_id" =~ ^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$ ]] || fail 20 'invalid backup ID'

test_mode="${KEYONLY_TEST_MODE:-0}"
if [[ "$test_mode" == 1 ]]; then
  fs_root="${KEYONLY_TEST_ROOT:?KEYONLY_TEST_ROOT is required}"
  sshd_exec="${KEYONLY_TEST_BIN:?KEYONLY_TEST_BIN is required}/sshd"
  systemctl_exec="$KEYONLY_TEST_BIN/systemctl"
  backup_root="$fs_root$backup_root_arg"
else
  (( EUID == 0 )) || fail 40 'root privileges are required'
  fs_root=''; sshd_exec="$sshd_bin"
  systemctl_exec="$(command -v systemctl)" || fail 20 'systemctl was not found'
  backup_root="$backup_root_arg"
fi
[[ -x "$sshd_exec" && -x "$systemctl_exec" ]] || fail 20 'required command is not executable'
runtime="$fs_root/run/keyonly-ssh"
keyonly_transaction_lock "$runtime" || fail 70 'could not lock the SSH policy'
pending_id=''
if [[ -d "$runtime/pending" ]]; then
  [[ "$(< "$runtime/pending/backup-id")" == "$backup_id" ]] || fail 70 'a different SSH policy transaction is pending'
  pending_id="$(< "$runtime/pending/id")"
fi
root_real="$(realpath -e "$backup_root")" || fail 90 'backup root does not exist'
backup_dir="$backup_root/$backup_id"
backup_real="$(realpath -e "$backup_dir")" || fail 90 'backup does not exist'
[[ "$backup_real" == "$root_real/$backup_id" ]] || fail 90 'backup escapes the configured root'
[[ -d "$backup_dir" && ! -L "$backup_dir" ]] || fail 90 'backup is not a regular directory'
[[ -z "$(find "$backup_dir" -type l -print -quit)" ]] || fail 90 'backup contains a symbolic link'
manifest="$backup_dir/manifest.tsv"
[[ -f "$manifest" && ! -L "$manifest" ]] || fail 90 'backup manifest is missing'

IFS=$'\t' read -r identity version manifest_id extra < "$manifest"
[[ "$identity" == KEYONLY_SSH_BACKUP && "$version" == 1 && "$manifest_id" == "$backup_id" && -z "${extra:-}" ]] || fail 90 'invalid backup manifest identity'
declare -A entries=()
line_number=0
while IFS=$'\t' read -r state hash relative extra; do
  line_number=$((line_number + 1))
  (( line_number == 1 )) && continue
  [[ -n "$state" && -n "$hash" && -n "$relative" && -z "${extra:-}" ]] || fail 90 'malformed backup manifest entry'
  valid_relative "$relative" || fail 90 'unsafe backup path'
  [[ -z "${entries[$relative]+x}" ]] || fail 90 'duplicate backup path'
  entries[$relative]="$state"
  case "$state" in
    PRESENT)
      [[ "$hash" =~ ^[0-9a-f]{64}$ ]] || fail 90 'invalid backup hash'
      source_file="$backup_dir/files/$relative"
      [[ -f "$source_file" && ! -L "$source_file" ]] || fail 90 'backup file is missing'
      actual="$(sha256sum "$source_file" | awk '{print $1}')"
      [[ "$actual" == "$hash" ]] || fail 90 'backup hash mismatch'
      ;;
    ABSENT)
      [[ "$hash" == - && "$relative" == 'etc/ssh/sshd_config.d/00-keyonly-ssh.conf' ]] || fail 90 'invalid absence record'
      ;;
    *) fail 90 'unknown backup manifest state' ;;
  esac
done < "$manifest"
[[ -n "${entries[etc/ssh/sshd_config]+x}" ]] || fail 90 'main sshd_config is not backed up'

for relative in "${!entries[@]}"; do
  destination="$fs_root/$relative"
  case "${entries[$relative]}" in
    PRESENT)
      [[ -d "${destination%/*}" && ! -L "${destination%/*}" ]] || fail 90 'restore destination is unsafe'
      temporary="${destination%/*}/.${destination##*/}.keyonly-restore.$$"
      cp -p -- "$backup_dir/files/$relative" "$temporary" || fail 90 'backup restore copy failed'
      mv -fT -- "$temporary" "$destination" || fail 90 'backup restore move failed'
      ;;
    ABSENT) rm -f -- "$destination" ;;
  esac
done
"$sshd_exec" -t >/dev/null 2>&1 || fail 70 'restored sshd syntax is invalid'
"$systemctl_exec" reload "$service" >/dev/null 2>&1 || fail 70 'SSH service reload failed'
active="$($systemctl_exec is-active "$service" 2>/dev/null)" || fail 70 'SSH service is not active'
[[ "$active" == active ]] || fail 70 'SSH service is not active'
if [[ -n "$pending_id" ]]; then
  keyonly_finish_locked "$runtime" "$fs_root/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" "$systemctl_exec" "$pending_id" abort ||
    fail 70 'could not clear the recovered SSH transaction'
fi
printf 'ROLLBACK_STATUS=success\nBACKUP_ID=%s\nSSHD_SYNTAX=ok\nSERVICE_ACTIVE=active\n' "$backup_id"
