#!/usr/bin/env bash

keyonly_remote_token() { od -An -N6 -tx1 /dev/urandom | tr -d ' \n'; }

keyonly_prepare_workflow() {
  [[ "${KEYONLY_CONFIG[KEYONLY_REQUIRE_PUBLICKEY_ONLY]}" == true &&
     "${KEYONLY_CONFIG[KEYONLY_DISABLE_PASSWORD_AUTH]}" == true &&
     "${KEYONLY_CONFIG[KEYONLY_DISABLE_KBD_INTERACTIVE]}" == true ]] || return 10
  keyonly_prepare_known_hosts
}

keyonly_remote_command() {
  local script_name="$1" privileged="$2"
  shift 2
  local command_prefix='' quoted argument
  [[ "$privileged" == 1 ]] && command_prefix='sudo '
  printf -v quoted '%q' "\$HOME/$script_name"
  KEYONLY_REMOTE_COMMAND="${command_prefix}bash $quoted"
  for argument in "$@"; do
    printf -v quoted '%q' "$argument"
    KEYONLY_REMOTE_COMMAND+=" $quoted"
  done
}

keyonly_run_remote_script() {
  local source_name="$1" privileged="$2"
  shift 2
  local token remote_name output status
  token="$(keyonly_remote_token)"
  remote_name=".keyonly-script-$token"
  keyonly_scp_to "$KEYONLY_ROOT/lib/remote/$source_name" "$remote_name" || return $?
  keyonly_remote_command "$remote_name" "$privileged" "$@"
  set +e
  if [[ "$privileged" == 1 ]]; then output="$(keyonly_ssh_tty "$KEYONLY_REMOTE_COMMAND")"; status=$?
  else output="$(keyonly_ssh "$KEYONLY_REMOTE_COMMAND")"; status=$?; fi
  set -e
  keyonly_ssh "rm -f \"\$HOME/$remote_name\"" >/dev/null 2>&1 || true
  (( status == 0 )) || return "$status"
  printf '%s\n' "$output" | tr -d '\r'
}

keyonly_audit_values() {
  KEYONLY_AUDIT_OUTPUT="$(keyonly_run_remote_script audit-linux.sh 1 --target-user "${KEYONLY_CONFIG[KEYONLY_USER]}")" || return $?
  KEYONLY_SERVICE="$(awk -F= '$1=="SERVICE_NAME" {print $2}' <<< "$KEYONLY_AUDIT_OUTPUT")"
  KEYONLY_SSHD_BIN="$(awk -F= '$1=="SSHD_BIN" {print $2}' <<< "$KEYONLY_AUDIT_OUTPUT")"
  [[ "$KEYONLY_SERVICE" == ssh.service || "$KEYONLY_SERVICE" == sshd.service ]] || return 60
  [[ "$KEYONLY_SSHD_BIN" == /usr/sbin/sshd || "$KEYONLY_SSHD_BIN" == /sbin/sshd ]] || return 60
  grep -qx 'INCLUDE_LAYOUT=supported' <<< "$KEYONLY_AUDIT_OUTPUT" || return 60
}

keyonly_public_fingerprint() {
  local output
  output="$(ssh-keygen -lf "${KEYONLY_CONFIG[KEYONLY_PUBLIC_KEY_PATH]}")" || return 20
  KEYONLY_PUBLIC_FINGERPRINT="$(awk '{print $2}' <<< "$output")"
  [[ "$KEYONLY_PUBLIC_FINGERPRINT" =~ ^SHA256:[A-Za-z0-9+/]{43}=?$ ]] || return 20
}

keyonly_json_escape() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//\"/\\\"}"
  value="${value//$'\n'/\\n}"
  value="${value//$'\r'/\\r}"
  KEYONLY_JSON_VALUE="$value"
}

keyonly_write_report() {
  local command="$1" status="$2" extra="${3:-}" report_dir="${KEYONLY_CONFIG[KEYONLY_REPORT_DIR]}" timestamp report
  timestamp="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  mkdir -p -- "$report_dir" || return 20
  chmod 700 -- "$report_dir" 2>/dev/null || true
  report="$report_dir/${timestamp//:/-}-$command.txt"
  {
    printf 'TOOL=KeyOnly SSH\nTIMESTAMP=%s\nCOMMAND=%s\nSTATUS=%s\nHOST=%s\nPORT=%s\nUSER=%s\nHOST_FINGERPRINT=%s\n' \
      "$timestamp" "$command" "$status" "${KEYONLY_CONFIG[KEYONLY_HOST]}" "${KEYONLY_CONFIG[KEYONLY_PORT]}" \
      "${KEYONLY_CONFIG[KEYONLY_USER]}" "${KEYONLY_CONFIG[KEYONLY_HOST_KEY_FINGERPRINT]}"
    [[ -z "${KEYONLY_PUBLIC_FINGERPRINT:-}" ]] || printf 'PUBLIC_KEY_FINGERPRINT=%s\n' "$KEYONLY_PUBLIC_FINGERPRINT"
    [[ -z "$extra" ]] || printf '%s\n' "$extra"
  } > "$report"
  chmod 600 -- "$report" 2>/dev/null || true
  if grep -Eq 'BEGIN (OPENSSH|RSA|EC|DSA) PRIVATE KEY|AAAAC3|password=|passphrase=' "$report" 2>/dev/null; then rm -f "$report"; return 20; fi
  # shellcheck disable=SC2034 # Public workflow state consumed by callers.
  KEYONLY_REPORT_PATH="$report"
  if [[ "${KEYONLY_JSON:-0}" == 1 ]]; then
    keyonly_json_escape "$report"; local json_report="$KEYONLY_JSON_VALUE"
    printf '{"tool":"KeyOnly SSH","command":"%s","status":"%s","host":"%s","port":%s,"report":"%s"}\n' \
      "$command" "$status" "${KEYONLY_CONFIG[KEYONLY_HOST]}" "${KEYONLY_CONFIG[KEYONLY_PORT]}" "$json_report"
  else
    printf 'KeyOnly SSH: %s (%s)\nReport: %s\n' "$command" "$status" "$report"
  fi
}

keyonly_cmd_audit() {
  keyonly_prepare_workflow || return $?
  keyonly_public_fingerprint || return $?
  keyonly_audit_values || return $?
  keyonly_write_report audit success "$KEYONLY_AUDIT_OUTPUT"
}

keyonly_cmd_install_key() {
  keyonly_prepare_workflow || return $?
  keyonly_public_fingerprint || return $?
  local token script_remote key_remote command status
  token="$(keyonly_remote_token)"; script_remote=".keyonly-script-$token"; key_remote=".keyonly-upload.$token"
  keyonly_scp_bootstrap_to "$KEYONLY_ROOT/lib/remote/install-key-linux.sh" "$script_remote" || return $?
  keyonly_scp_bootstrap_to "${KEYONLY_CONFIG[KEYONLY_PUBLIC_KEY_PATH]}" "$key_remote" || return $?
  command="bash \"\$HOME/$script_remote\" --uploaded-key \"\$HOME/$key_remote\" --target-user ${KEYONLY_CONFIG[KEYONLY_USER]}"
  keyonly_ssh_bootstrap "$command" >/dev/null || status=$?
  keyonly_ssh_bootstrap "rm -f \"\$HOME/$script_remote\" \"\$HOME/$key_remote\"" >/dev/null 2>&1 || true
  [[ -z "${status:-}" ]] || return "$status"
  keyonly_ssh true >/dev/null || return 40
  keyonly_write_report install-key success 'KEY_LOGIN=success'
}

keyonly_cmd_apply() {
  keyonly_prepare_workflow || return $?
  keyonly_ssh true >/dev/null || return 40
  keyonly_audit_values || return $?
  KEYONLY_APPLY_OUTPUT="$(keyonly_run_remote_script apply-linux.sh 1 --service "$KEYONLY_SERVICE" --sshd-bin "$KEYONLY_SSHD_BIN" --backup-root "${KEYONLY_CONFIG[KEYONLY_BACKUP_ROOT]}")" || return $?
  KEYONLY_BACKUP_ID="$(awk -F= '$1=="BACKUP_ID" {print $2}' <<< "$KEYONLY_APPLY_OUTPUT")"
  [[ "$KEYONLY_BACKUP_ID" =~ ^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$ ]] || return 70
  keyonly_write_report apply success "$KEYONLY_APPLY_OUTPUT"
}

keyonly_cmd_verify() {
  keyonly_prepare_workflow || return $?
  keyonly_ssh true >/dev/null || return 80
  keyonly_audit_values || return $?
  KEYONLY_VERIFY_OUTPUT="$(keyonly_run_remote_script verify-linux.sh 1 --service "$KEYONLY_SERVICE" --sshd-bin "$KEYONLY_SSHD_BIN")" || return $?
  keyonly_password_auth_rejected || return 81
  keyonly_write_report verify success "$KEYONLY_VERIFY_OUTPUT" || return $?
}

keyonly_cleanup_after_success() {
  local policy="${KEYONLY_CONFIG[KEYONLY_BACKUP_POLICY]}" confirmation
  [[ "$policy" != keep ]] || return 0
  if [[ "$policy" == delete-on-success ]]; then
    [[ -n "${KEYONLY_BACKUP_ID:-}" ]] || return 20
    if [[ "${KEYONLY_ASSUME_YES:-0}" != 1 ]]; then
      printf 'Type backup ID %s to delete it: ' "$KEYONLY_BACKUP_ID" >&2; read -r confirmation
      [[ "$confirmation" == "$KEYONLY_BACKUP_ID" ]] || return 0
    fi
    keyonly_run_remote_script backup-linux.sh 1 delete --backup-root "${KEYONLY_CONFIG[KEYONLY_BACKUP_ROOT]}" --backup-id "$KEYONLY_BACKUP_ID" --confirmed >/dev/null
  else
    if [[ "${KEYONLY_ASSUME_YES:-0}" != 1 ]]; then
      printf 'Type DELETE OLD BACKUPS to retain only the latest: ' >&2; read -r confirmation
      [[ "$confirmation" == 'DELETE OLD BACKUPS' ]] || return 0
    fi
    keyonly_run_remote_script backup-linux.sh 1 retain-latest --backup-root "${KEYONLY_CONFIG[KEYONLY_BACKUP_ROOT]}" --confirmed >/dev/null
  fi
}

keyonly_cmd_harden() {
  keyonly_prepare_workflow || return $?
  if ! keyonly_ssh true >/dev/null 2>&1; then keyonly_cmd_install_key >/dev/null || return $?; fi
  keyonly_audit_values || return $?
  keyonly_cmd_apply >/dev/null || return $?
  keyonly_cmd_verify >/dev/null || return $?
  keyonly_public_fingerprint || return $?
  keyonly_write_report harden success "BACKUP_ID=$KEYONLY_BACKUP_ID" || return $?
  keyonly_cleanup_after_success
}

keyonly_cmd_rollback() {
  local backup_id="$1"
  keyonly_prepare_workflow || return $?
  keyonly_audit_values || return $?
  local output
  output="$(keyonly_run_remote_script rollback-linux.sh 1 --service "$KEYONLY_SERVICE" --sshd-bin "$KEYONLY_SSHD_BIN" --backup-root "${KEYONLY_CONFIG[KEYONLY_BACKUP_ROOT]}" --backup-id "$backup_id")" || return $?
  keyonly_ssh true >/dev/null || return 80
  keyonly_write_report rollback success "$output"
}

keyonly_cmd_cleanup_backups() {
  keyonly_prepare_workflow || return $?
  [[ "${KEYONLY_CONFIG[KEYONLY_BACKUP_POLICY]}" != keep ]] || { keyonly_write_report cleanup-backups success 'BACKUP_CLEANUP=kept'; return; }
  keyonly_cleanup_after_success
  keyonly_write_report cleanup-backups success 'BACKUP_CLEANUP=completed'
}
