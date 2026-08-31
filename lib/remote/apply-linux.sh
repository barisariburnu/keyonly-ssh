#!/usr/bin/env bash
set -euo pipefail
PATH='/usr/sbin:/usr/bin:/sbin:/bin'
umask 077

fail() { printf 'KeyOnly SSH apply: %s\n' "$2" >&2; exit "$1"; }
valid_backup_root() {
  [[ "$1" =~ ^/root(/[A-Za-z0-9._-]+)+$ ]] || return 1
  [[ "$1" != *'/.' && "$1" != *'/..' && "$1" != *'/./'* && "$1" != *'/../'* ]]
}

service=''; sshd_bin=''; backup_root_arg=''
seen_service=0; seen_bin=0; seen_root=0
while (( $# > 0 )); do
  case "$1" in
    --service) (( $# >= 2 && seen_service == 0 )) || fail 20 'invalid --service'; service="$2"; seen_service=1; shift 2 ;;
    --sshd-bin) (( $# >= 2 && seen_bin == 0 )) || fail 20 'invalid --sshd-bin'; sshd_bin="$2"; seen_bin=1; shift 2 ;;
    --backup-root) (( $# >= 2 && seen_root == 0 )) || fail 20 'invalid --backup-root'; backup_root_arg="$2"; seen_root=1; shift 2 ;;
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
  if (( transaction_success == 0 && managed_changed == 1 )); then restore_managed; fi
  [[ -z "${creating:-}" ]] || rm -rf -- "$creating"
  exit "$status"
}
trap on_exit EXIT

managed_tmp="$dropin_dir/.00-keyonly-ssh.conf.$$"
printf '%s\n' \
  '# Managed by KeyOnly SSH. Do not edit.' \
  'PubkeyAuthentication yes' \
  'PasswordAuthentication no' \
  'KbdInteractiveAuthentication no' \
  'ChallengeResponseAuthentication no' \
  'AuthenticationMethods publickey' > "$managed_tmp"
chmod 600 -- "$managed_tmp" 2>/dev/null || [[ "$test_mode" == 1 ]] || fail 70 'managed file mode could not be set'
managed_changed=1
mv -f -- "$managed_tmp" "$managed" || fail 70 'managed configuration could not be installed'

"$sshd_exec" -t >/dev/null 2>&1 || fail 70 'sshd syntax validation failed'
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
