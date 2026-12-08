#!/usr/bin/env bash
set -euo pipefail
PATH='/usr/sbin:/usr/bin:/sbin:/bin'

fail() {
  printf 'KeyOnly SSH key installation: %s\n' "$2" >&2
  exit "$1"
}

uploaded_key=''
target_user=''
while (( $# > 0 )); do
  case "$1" in
    --uploaded-key)
      (( $# >= 2 )) || fail 20 'missing --uploaded-key value'
      uploaded_key="$2"
      shift 2
      ;;
    --target-user)
      (( $# >= 2 )) || fail 20 'missing --target-user value'
      target_user="$2"
      shift 2
      ;;
    *) fail 20 "unknown argument: $1" ;;
  esac
done
[[ "$target_user" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || fail 20 'invalid target user'
[[ -n "$uploaded_key" ]] || fail 20 'uploaded key path is required'

test_mode="${KEYONLY_TEST_MODE:-0}"
if [[ "$test_mode" == 1 ]]; then
  target_uid="$(id -u)"
  target_home="${KEYONLY_TEST_HOME:?KEYONLY_TEST_HOME is required in test mode}"
  if [[ -n "${KEYONLY_TEST_BIN:-}" ]]; then
    ssh_keygen_exec="$KEYONLY_TEST_BIN/ssh-keygen"
  else
    ssh_keygen_exec="$(command -v ssh-keygen)" || fail 20 'ssh-keygen was not found'
  fi
else
  passwd_record="$(getent passwd "$target_user")" || fail 20 'target user does not exist'
  IFS=: read -r _ _ target_uid _ _ target_home _ <<< "$passwd_record"
  ssh_keygen_exec="$(command -v ssh-keygen)" || fail 20 'ssh-keygen was not found'
fi
[[ -x "$ssh_keygen_exec" ]] || fail 20 'ssh-keygen is not executable'
[[ "$target_home" == /* && "$target_home" != / ]] || fail 20 'invalid target home'
(( EUID == target_uid )) || fail 40 'this script must run as the target user'

upload_parent="${uploaded_key%/*}"
upload_name="${uploaded_key##*/}"
[[ "$upload_parent" == "$target_home" && "$upload_name" =~ ^\.keyonly-upload\.[A-Za-z0-9._-]+$ ]] || fail 20 'uploaded key must be a direct temporary child of the target home'
cleanup_upload() { rm -f -- "$uploaded_key"; }
trap cleanup_upload EXIT
[[ -f "$uploaded_key" && ! -L "$uploaded_key" ]] || fail 20 'uploaded key is not a regular non-symlink file'
upload_uid="$(stat -c '%u' "$uploaded_key")" || fail 20 'uploaded key owner could not be read'
[[ "$upload_uid" == "$target_uid" ]] || fail 20 'uploaded key is not owned by the target user'

line_count="$(awk 'END { print NR }' "$uploaded_key")"
[[ "$line_count" == 1 ]] || fail 20 'uploaded key must contain exactly one line'
IFS=' ' read -r key_type key_data key_comment extra < "$uploaded_key" || fail 20 'uploaded key could not be read'
[[ -n "$key_type" && -n "$key_data" && -n "$key_comment" && -z "${extra:-}" ]] || fail 20 'uploaded key must contain exactly three fields'
case "$key_type" in
  ssh-ed25519|ecdsa-sha2-nistp256|ssh-rsa) ;;
  *) fail 20 'unsupported public-key type' ;;
esac
"$ssh_keygen_exec" -lf "$uploaded_key" >/dev/null 2>&1 || fail 20 'uploaded public key is malformed'

ssh_dir="$target_home/.ssh"
authorized_keys="$ssh_dir/authorized_keys"
[[ ! -L "$ssh_dir" && ! -L "$authorized_keys" ]] || fail 20 'SSH destination contains a symlink'
if [[ -e "$ssh_dir" ]]; then
  [[ "$(stat -c '%u' "$ssh_dir")" == "$target_uid" ]] || fail 20 '.ssh is not owned by the target user'
fi
windows_test_mode=0
if [[ "$test_mode" == 1 ]]; then
  case "$(uname -s)" in MINGW*|MSYS*) windows_test_mode=1 ;; esac
fi
if (( windows_test_mode == 1 )); then
  mkdir -p -- "$ssh_dir" || fail 20 'could not create .ssh directory'
  [[ -e "$authorized_keys" ]] || : > "$authorized_keys"
else
  install -d -m 700 -- "$ssh_dir" || fail 20 'could not create .ssh directory'
  if [[ ! -e "$authorized_keys" ]]; then
    install -m 600 /dev/null "$authorized_keys" || fail 20 'could not create authorized_keys'
  fi
fi
[[ -f "$authorized_keys" && ! -L "$authorized_keys" ]] || fail 20 'authorized_keys is not a regular file'
[[ "$(stat -c '%u' "$authorized_keys")" == "$target_uid" ]] || fail 20 'authorized_keys is not owned by the target user'

key_status='present'
complete_key="$(< "$uploaded_key")"
# authorized_keys puts options in one field, with whitespace allowed inside
# double quotes. Only inspect the key fields, never options or comments.
matches_key="$(awk -v type="$key_type" -v blob="$key_data" '
  BEGIN { sub(/=+$/, "", blob) }
  /^[[:space:]]*(#|$)/ { next }
  {
    record=$0
    sub(/^[[:space:]]+/, "", record)
    split(record, field, /[[:space:]]+/)
    if (field[1] != type) {
      quoted=0
      for (i=1; i<=length(record); i++) {
        ch=substr(record, i, 1)
        if (quoted && ch == "\\" && substr(record, i+1, 1) == "\"") i++
        else if (ch == "\"") quoted=!quoted
        else if (!quoted && ch ~ /[[:space:]]/) break
      }
      record=substr(record, i)
      sub(/^[[:space:]]+/, "", record)
      split(record, field, /[[:space:]]+/)
    }
    sub(/=+$/, "", field[2])
    if (field[1] == type && field[2] == blob) { print "yes"; exit }
  }
' "$authorized_keys")" || fail 20 'could not inspect existing authorized keys'
if [[ "$matches_key" != yes ]]; then
  if [[ -s "$authorized_keys" && -n "$(tail -c 1 -- "$authorized_keys")" ]]; then
    printf '\n' >> "$authorized_keys" || fail 20 'could not separate the authorized key record'
  fi
  printf '%s\n' "$complete_key" >> "$authorized_keys" || fail 20 'could not append authorized key'
  key_status='installed'
fi
if (( windows_test_mode == 0 )); then
  chmod 700 -- "$ssh_dir"
  chmod 600 -- "$authorized_keys"
fi
if command -v restorecon >/dev/null 2>&1; then
  restorecon -R "$ssh_dir" >/dev/null 2>&1 || true
fi

fingerprint="$("$ssh_keygen_exec" -lf "$uploaded_key" | awk '{print $2}')"
printf 'KEY_STATUS=%s\nKEY_FINGERPRINT=%s\n' "$key_status" "$fingerprint"
