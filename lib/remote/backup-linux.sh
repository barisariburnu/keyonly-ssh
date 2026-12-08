#!/usr/bin/env bash
set -euo pipefail
PATH='/usr/sbin:/usr/bin:/sbin:/bin'
if ! declare -F keyonly_transaction_lock >/dev/null; then
  # shellcheck source=lib/remote/transaction-linux.sh
  source "${BASH_SOURCE[0]%/*}/transaction-linux.sh"
fi

fail() { printf 'KeyOnly SSH backup management: %s\n' "$2" >&2; exit "$1"; }
valid_backup_root() {
  [[ "$1" =~ ^/root(/[A-Za-z0-9._-]+)+$ ]] || return 1
  [[ "$1" != *'/.' && "$1" != *'/..' && "$1" != *'/./'* && "$1" != *'/../'* ]]
}
valid_id() { [[ "$1" =~ ^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$ ]]; }
valid_relative() {
  [[ "$1" == 'etc/ssh/sshd_config' || "$1" =~ ^etc/ssh/sshd_config\.d/[A-Za-z0-9._-]+\.conf$ ]]
}

(( $# >= 1 )) || fail 20 'subcommand is required'
subcommand="$1"; shift
backup_root_arg=''; backup_id=''; confirmed=0
declare -A seen=()
while (( $# > 0 )); do
  case "$1" in
    --backup-root|--backup-id)
      key="$1"; (( $# >= 2 )) || fail 20 "missing value for $key"
      [[ -z "${seen[$key]+x}" ]] || fail 20 "duplicate argument: $key"
      seen[$key]=1
      [[ "$key" == --backup-root ]] && backup_root_arg="$2" || backup_id="$2"
      shift 2 ;;
    --confirmed)
      [[ -z "${seen[$1]+x}" ]] || fail 20 'duplicate --confirmed'
      seen[$1]=1; confirmed=1; shift ;;
    *) fail 20 "unknown argument: $1" ;;
  esac
done
[[ "$subcommand" == list || "$subcommand" == delete || "$subcommand" == retain-latest ]] || fail 20 'unknown backup subcommand'
valid_backup_root "$backup_root_arg" || fail 20 'backup root must be a constrained child of /root'
if [[ "$subcommand" == delete ]]; then valid_id "$backup_id" || fail 20 'invalid backup ID'; else [[ -z "$backup_id" ]] || fail 20 '--backup-id is valid only for delete'; fi
if [[ "$subcommand" == list ]]; then (( confirmed == 0 )) || fail 20 '--confirmed is not valid for list'; else (( confirmed == 1 )) || fail 90 'backup deletion was not confirmed'; fi

if [[ "${KEYONLY_TEST_MODE:-0}" == 1 ]]; then
  fs_root="${KEYONLY_TEST_ROOT:?KEYONLY_TEST_ROOT is required}"
  backup_root="$fs_root$backup_root_arg"
else
  (( EUID == 0 )) || fail 40 'root privileges are required'
  fs_root=''; backup_root="$backup_root_arg"
fi
keyonly_transaction_lock "$fs_root/run/keyonly-ssh" || fail 90 'could not lock SSH backups'
if [[ "$subcommand" != list && -e "$fs_root/run/keyonly-ssh/pending" ]]; then
  fail 90 'backup cleanup must wait for the pending SSH transaction'
fi
root_real="$(realpath -e "$backup_root")" || fail 90 'backup root does not exist'
expected_parent="$(realpath -e "$fs_root/root")" || fail 90 'root parent does not exist'
[[ "$root_real" == "$expected_parent/"* && "$root_real" != "$expected_parent" ]] || fail 90 'backup root escapes /root'
[[ -d "$backup_root" && ! -L "$backup_root" ]] || fail 90 'backup root is unsafe'

validate_candidate() {
  local id="$1" directory="$backup_root/$1" candidate_real manifest identity version manifest_id extra state hash relative source_file actual line_number=0
  valid_id "$id" || return 1
  candidate_real="$(realpath -e "$directory")" || return 1
  [[ "$candidate_real" == "$root_real/$id" && -d "$directory" && ! -L "$directory" ]] || return 1
  [[ -z "$(find "$directory" -type l -print -quit)" ]] || return 1
  manifest="$directory/manifest.tsv"
  [[ -f "$manifest" && ! -L "$manifest" ]] || return 1
  IFS=$'\t' read -r identity version manifest_id extra < "$manifest"
  [[ "$identity" == KEYONLY_SSH_BACKUP && "$version" == 1 && "$manifest_id" == "$id" && -z "${extra:-}" ]] || return 1
  declare -A local_entries=()
  while IFS=$'\t' read -r state hash relative extra; do
    line_number=$((line_number + 1)); (( line_number == 1 )) && continue
    [[ -n "$state" && -n "$hash" && -n "$relative" && -z "${extra:-}" ]] || return 1
    valid_relative "$relative" || return 1
    [[ -z "${local_entries[$relative]+x}" ]] || return 1
    local_entries[$relative]=1
    case "$state" in
      PRESENT)
        [[ "$hash" =~ ^[0-9a-f]{64}$ ]] || return 1
        source_file="$directory/files/$relative"
        [[ -f "$source_file" && ! -L "$source_file" ]] || return 1
        actual="$(sha256sum "$source_file" | awk '{print $1}')"
        [[ "$actual" == "$hash" ]] || return 1 ;;
      ABSENT) [[ "$hash" == - && "$relative" == 'etc/ssh/sshd_config.d/00-keyonly-ssh.conf' ]] || return 1 ;;
      *) return 1 ;;
    esac
  done < "$manifest"
  [[ -n "${local_entries[etc/ssh/sshd_config]+x}" ]]
}

collect_ids() {
  local child id
  KEYONLY_BACKUP_IDS=()
  shopt -s nullglob
  for child in "$backup_root"/*; do
    id="${child##*/}"
    valid_id "$id" || continue
    validate_candidate "$id" || fail 90 "invalid backup candidate: $id"
    KEYONLY_BACKUP_IDS+=("$id")
  done
  shopt -u nullglob
  if (( ${#KEYONLY_BACKUP_IDS[@]} > 0 )); then
    mapfile -t KEYONLY_BACKUP_IDS < <(printf '%s\n' "${KEYONLY_BACKUP_IDS[@]}" | sort)
  fi
}

case "$subcommand" in
  list)
    collect_ids
    for id in "${KEYONLY_BACKUP_IDS[@]}"; do printf 'BACKUP_ID=%s\n' "$id"; done
    ;;
  delete)
    validate_candidate "$backup_id" || fail 90 'backup candidate failed validation'
    target="$backup_root/$backup_id"
    [[ "$(realpath -e "$target")" == "$root_real/$backup_id" ]] || fail 90 'delete target escaped backup root'
    rm -rf -- "$target"
    printf 'BACKUP_DELETE_STATUS=success\nBACKUP_ID=%s\n' "$backup_id"
    ;;
  retain-latest)
    collect_ids
    (( ${#KEYONLY_BACKUP_IDS[@]} > 0 )) || { printf 'BACKUP_RETAIN_STATUS=no-backups\n'; exit 0; }
    latest="${KEYONLY_BACKUP_IDS[${#KEYONLY_BACKUP_IDS[@]}-1]}"
    for id in "${KEYONLY_BACKUP_IDS[@]}"; do
      [[ "$id" == "$latest" ]] && continue
      target="$backup_root/$id"
      [[ "$(realpath -e "$target")" == "$root_real/$id" ]] || fail 90 'delete target escaped backup root'
      rm -rf -- "$target"
    done
    printf 'BACKUP_RETAIN_STATUS=success\nLATEST_BACKUP_ID=%s\n' "$latest"
    ;;
esac
