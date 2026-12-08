#!/usr/bin/env bash
set -euo pipefail
PATH='/usr/sbin:/usr/bin:/sbin:/bin'
if ! declare -F keyonly_check_unconditional_policy >/dev/null; then
  # shellcheck source=lib/remote/policy-linux.sh
  source "${BASH_SOURCE[0]%/*}/policy-linux.sh"
fi
if ! declare -F keyonly_finish_locked >/dev/null; then
  # shellcheck source=lib/remote/transaction-linux.sh
  source "${BASH_SOURCE[0]%/*}/transaction-linux.sh"
fi
umask 077

fail() { printf 'KeyOnly SSH apply: %s\n' "$2" >&2; exit "$1"; }
valid_backup_root() {
  [[ "$1" =~ ^/root(/[A-Za-z0-9._-]+)+$ ]] || return 1
  [[ "$1" != *'/.' && "$1" != *'/..' && "$1" != *'/./'* && "$1" != *'/../'* ]]
}

service=''; sshd_bin=''; backup_root_arg=''; transaction_id=''
seen_service=0; seen_bin=0; seen_root=0
while (( $# > 0 )); do
  case "$1" in
    --service) (( $# >= 2 && seen_service == 0 )) || fail 20 'invalid --service'; service="$2"; seen_service=1; shift 2 ;;
    --sshd-bin) (( $# >= 2 && seen_bin == 0 )) || fail 20 'invalid --sshd-bin'; sshd_bin="$2"; seen_bin=1; shift 2 ;;
    --backup-root) (( $# >= 2 && seen_root == 0 )) || fail 20 'invalid --backup-root'; backup_root_arg="$2"; seen_root=1; shift 2 ;;
    --transaction-id)
      if (( $# < 2 )) || [[ -n "$transaction_id" || ! "$2" =~ ^[0-9a-f]{12}$ ]]; then
        fail 20 'invalid --transaction-id'
      fi
      transaction_id="$2"; shift 2 ;;
    *) fail 20 "unknown argument: $1" ;;
  esac
done
[[ "$service" == ssh.service || "$service" == sshd.service ]] || fail 20 'unsupported SSH service'
[[ "$sshd_bin" == /usr/sbin/sshd || "$sshd_bin" == /sbin/sshd ]] || fail 20 'unsupported sshd binary'
valid_backup_root "$backup_root_arg" || fail 20 'backup root must be a constrained child of /root'

test_mode="${KEYONLY_TEST_MODE:-0}"
if [[ "$test_mode" == 1 ]]; then
  fs_root="${KEYONLY_TEST_ROOT:?KEYONLY_TEST_ROOT is required}"
  sshd_exec="${KEYONLY_TEST_BIN:?KEYONLY_TEST_BIN is required}/sshd"
  systemctl_exec="$KEYONLY_TEST_BIN/systemctl"
  backup_root="$fs_root$backup_root_arg"
else
  (( EUID == 0 )) || fail 40 'root privileges are required'
  fs_root=''
  sshd_exec="$sshd_bin"
  systemctl_exec="$(command -v systemctl)" || fail 20 'systemctl was not found'
  backup_root="$backup_root_arg"
fi
[[ -x "$sshd_exec" && -x "$systemctl_exec" ]] || fail 20 'required target command is not executable'
config="$fs_root/etc/ssh/sshd_config"
dropin_dir="$fs_root/etc/ssh/sshd_config.d"
managed="$dropin_dir/00-keyonly-ssh.conf"
runtime="$fs_root/run/keyonly-ssh"
pending="$runtime/pending"
runtime_include="Include \"$pending/candidate\""
keyonly_transaction_lock "$runtime" || fail 70 'could not lock the SSH policy'
[[ ! -e "$pending" ]] || fail 70 'an SSH policy transaction is pending'
[[ -f "$config" && ! -L "$config" ]] || fail 60 'sshd_config is not a regular file'
[[ -d "$dropin_dir" && ! -L "$dropin_dir" ]] || fail 60 'sshd drop-in directory is not supported'
[[ ! -L "$managed" ]] || fail 60 'managed configuration path is a symbolic link'
awk '
  /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
  tolower($1) == "match" { exit }
  tolower($1) == "include" && $2 == "/etc/ssh/sshd_config.d/*.conf" { found=1 }
  END { exit(found ? 0 : 1) }
' "$config" || fail 60 'supported sshd drop-in include was not found'
"$sshd_exec" -t >/dev/null 2>&1 || fail 70 'pre-change sshd syntax validation failed'
if [[ -n "$transaction_id" && "$test_mode" != 1 ]]; then
  keyonly_check_live_service "$systemctl_exec" "$service" "$sshd_exec" || fail 60 'SSH listener or startup options require manual review'
fi
keyonly_check_unconditional_policy "$sshd_exec" || fail 60 'conditional SSH policy requires manual review'
if [[ -n "$transaction_id" && -f "$managed" ]]; then
  awk -v runtime_include="$runtime_include" '
    /^[[:space:]]*(#|$)/ || $0 == runtime_include { next }
    tolower($1) ~ /^(pubkeyauthentication|passwordauthentication|kbdinteractiveauthentication|challengeresponseauthentication|authenticationmethods)$/ { next }
    { exit 1 }
  ' "$managed" || fail 60 'managed SSH file contains settings that require manual review'
fi

mkdir -p -- "$backup_root" || fail 90 'backup root could not be created'
chmod 700 -- "$backup_root" 2>/dev/null || [[ "$test_mode" == 1 ]] || fail 90 'backup root mode could not be set'
root_parent_real="$(realpath -e "$fs_root/root")" || fail 90 'root parent could not be resolved'
backup_root_real="$(realpath -e "$backup_root")" || fail 90 'backup root could not be resolved'
[[ "$backup_root_real" == "$root_parent_real/"* && "$backup_root_real" != "$root_parent_real" && ! -L "$backup_root" ]] || fail 90 'backup root escapes /root'
random_hex="$(od -An -N3 -tx1 /dev/urandom | tr -d ' \n')"
[[ "$random_hex" =~ ^[0-9a-f]{6}$ ]] || fail 90 'backup ID entropy failed'
backup_id="$(date +%Y%m%d-%H%M%S)-$random_hex"
creating="$backup_root/.creating-$backup_id"
backup_dir="$backup_root/$backup_id"
mkdir "$creating" || fail 90 'backup staging directory could not be created'
cleanup_creating() {
  local status=$?
  trap - EXIT
  [[ -z "${creating:-}" ]] || rm -rf -- "$creating"
  exit "$status"
}
trap cleanup_creating EXIT
mkdir -p "$creating/files/etc/ssh/sshd_config.d"
manifest="$creating/manifest.tsv"
printf 'KEYONLY_SSH_BACKUP\t1\t%s\n' "$backup_id" > "$manifest"

record_present() {
  local source="$1" relative="$2" destination="$creating/files/$2" hash
  [[ -f "$source" && ! -L "$source" ]] || fail 90 "backup source is not a regular file: $relative"
  mkdir -p -- "${destination%/*}"
  cp -p -- "$source" "$destination" || fail 90 "could not back up: $relative"
  hash="$(sha256sum "$destination" | awk '{print $1}')"
  [[ "$hash" =~ ^[0-9a-f]{64}$ ]] || fail 90 'backup hash failed'
  printf 'PRESENT\t%s\t%s\n' "$hash" "$relative" >> "$manifest"
}

record_present "$config" 'etc/ssh/sshd_config'
while IFS= read -r -d '' source; do
  base="${source##*/}"
  [[ "$base" != *$'\t'* && "$base" != *$'\n'* ]] || fail 90 'unsupported drop-in filename'
  record_present "$source" "etc/ssh/sshd_config.d/$base"
done < <(find "$dropin_dir" -maxdepth 1 -type f -name '*.conf' -print0 | sort -z)
if [[ ! -f "$managed" ]]; then
  printf 'ABSENT\t-\tetc/ssh/sshd_config.d/00-keyonly-ssh.conf\n' >> "$manifest"
fi
chmod 600 -- "$manifest" 2>/dev/null || [[ "$test_mode" == 1 ]] || fail 90 'manifest mode could not be set'
mv -- "$creating" "$backup_dir" || fail 90 'backup could not be finalized'
creating=''

transaction_success=0
managed_changed=0
pending_stage=''
recovery_script=''
timer_armed=0
restore_managed() {
  local saved="$backup_dir/files/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" restore_tmp
  if [[ -f "$saved" && ! -L "$saved" ]]; then
    restore_tmp="$dropin_dir/.00-keyonly-ssh.rollback.$$"
    cp -p -- "$saved" "$restore_tmp" && mv -f -- "$restore_tmp" "$managed"
  else
    rm -f -- "$managed"
  fi
  "$sshd_exec" -t >/dev/null 2>&1 || true
  "$systemctl_exec" reload "$service" >/dev/null 2>&1 || true
}
on_exit() {
  local status=$?
  trap - EXIT
  if (( transaction_success == 0 )); then
    if (( timer_armed == 1 )); then
      keyonly_finish_locked "$runtime" "$managed" "$systemctl_exec" "$transaction_id" abort || true
    else
      if (( managed_changed == 1 )); then restore_managed; fi
      if [[ -n "$recovery_script" ]]; then rm -f -- "$recovery_script"; fi
    fi
  fi
  [[ -z "$pending_stage" ]] || rm -rf -- "$pending_stage"
  [[ -z "${managed_tmp:-}" ]] || rm -f -- "$managed_tmp"
  [[ -z "${creating:-}" ]] || rm -rf -- "$creating"
  exit "$status"
}
trap on_exit EXIT
trap 'exit 70' HUP INT TERM

managed_tmp="$(mktemp "$dropin_dir/.keyonly-candidate.XXXXXX")" || fail 70 'could not stage SSH policy'
printf '%s\n' \
  '# Managed by KeyOnly SSH. Do not edit.' \
  'PubkeyAuthentication yes' \
  'PasswordAuthentication no' \
  'KbdInteractiveAuthentication no' \
  'ChallengeResponseAuthentication no' \
  'AuthenticationMethods publickey' > "$managed_tmp"
chmod 600 -- "$managed_tmp" 2>/dev/null || [[ "$test_mode" == 1 ]] || fail 70 'managed file mode could not be set'
if [[ -n "$transaction_id" ]]; then
  if [[ "$test_mode" == 1 ]]; then systemd_run="$KEYONLY_TEST_BIN/systemd-run"
  else systemd_run=/usr/bin/systemd-run; fi
  pending_stage="$(mktemp -d "$runtime/.staging.XXXXXX")" || fail 70 'could not stage pending policy'
  printf '%s\n' "$transaction_id" > "$pending_stage/id"
  printf '%s\n' "$service" > "$pending_stage/service"
  printf '%s\n' "$sshd_exec" > "$pending_stage/sshd"
  printf '%s\n' "$backup_id" > "$pending_stage/backup-id"
  cp -p -- "$managed_tmp" "$pending_stage/candidate"
  if [[ "$test_mode" != 1 ]] && command -v selinuxenabled >/dev/null && selinuxenabled; then
    chcon --reference="$config" -- "$pending_stage/candidate" || fail 70 'could not label pending SSH policy'
  fi
  # If the machine reboots, /run is cleared. OpenSSH then skips the missing
  # Include and uses the previous managed policy retained in the wrapper.
  printf '%s\n' '# KeyOnly SSH pending policy' "$runtime_include" > "$pending_stage/wrapper"
  if [[ -f "$managed" ]]; then
    cp -p -- "$managed" "$pending_stage/before"
    awk -v runtime_include="$runtime_include" '$0 != runtime_include && $0 != "# KeyOnly SSH pending policy"' \
      "$managed" >> "$pending_stage/wrapper"
  fi
  cp -- "$pending_stage/wrapper" "$managed_tmp"
  {
    declare -f keyonly_transaction_lock keyonly_finish_locked keyonly_finish_transaction
    printf '%s\n' 'keyonly_finish_transaction "$@"'
  } > "$pending_stage/recover.sh"
  recovery_script="$runtime/recover-$transaction_id.sh"
  mv -T -- "$pending_stage/recover.sh" "$recovery_script"
  "$systemd_run" --quiet --unit="keyonly-ssh-$transaction_id" --on-active=5min --on-unit-inactive=30s \
    /bin/bash "$recovery_script" "$runtime" "$managed" "$systemctl_exec" "$transaction_id" abort ||
    fail 70 'could not arm automatic SSH rollback'
  timer_armed=1
  mv -T -- "$pending_stage" "$pending" || fail 70 'could not publish pending policy'
  pending_stage=''
fi
managed_changed=1
mv -fT -- "$managed_tmp" "$managed" || fail 70 'managed configuration could not be installed'
managed_tmp=''
if [[ "$test_mode" != 1 ]] && command -v restorecon >/dev/null; then
  restorecon -- "$managed" || fail 70 'could not label the managed configuration'
fi

"$sshd_exec" -t >/dev/null 2>&1 || fail 70 'sshd syntax validation failed'
keyonly_check_unconditional_policy "$sshd_exec" || fail 60 'conditional SSH policy requires manual review'
effective="$($sshd_exec -T 2>/dev/null)" || fail 70 'effective sshd settings could not be read'
value_for() { awk -v wanted="$1" '$1 == wanted { print $2; exit }' <<< "$effective"; }
pubkey="$(value_for pubkeyauthentication)"; password="$(value_for passwordauthentication)"
kbd="$(value_for kbdinteractiveauthentication)"; methods="$(value_for authenticationmethods)"
[[ "$pubkey" == yes && "$password" == no && "$kbd" == no && "$methods" == publickey ]] || fail 70 'effective SSH authentication is not public-key only'
"$systemctl_exec" reload "$service" >/dev/null 2>&1 || fail 70 'SSH service reload failed'
active="$($systemctl_exec is-active "$service" 2>/dev/null)" || fail 70 'SSH service is not active'
[[ "$active" == active ]] || fail 70 'SSH service is not active'

transaction_success=1
printf '%s\n' \
  'APPLY_STATUS=success' "BACKUP_ID=$backup_id" \
  'PUBKEY_AUTH=yes' 'PASSWORD_AUTH=no' 'KBD_INTERACTIVE_AUTH=no' \
  'AUTHENTICATION_METHODS=publickey' 'SERVICE_ACTIVE=active' 'SSHD_SYNTAX=ok'
