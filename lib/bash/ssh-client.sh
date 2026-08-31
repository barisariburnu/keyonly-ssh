#!/usr/bin/env bash

keyonly_transport_error() {
  printf 'KeyOnly SSH: %s\n' "$2" >&2
  return "$1"
}

keyonly_resolve_ssh_commands() {
  local name resolved
  for name in ssh scp ssh-keyscan ssh-keygen; do
    resolved="$(command -v "$name" 2>/dev/null)" || {
      keyonly_transport_error 20 "required command not found: $name"
      return 20
    }
    case "$name" in
      ssh) KEYONLY_SSH_EXE="$resolved" ;;
      scp) KEYONLY_SCP_EXE="$resolved" ;;
      ssh-keyscan) KEYONLY_KEYSCAN_EXE="$resolved" ;;
      ssh-keygen) KEYONLY_KEYGEN_EXE="$resolved" ;;
    esac
  done
}

keyonly_target() {
  local host="${KEYONLY_CONFIG[KEYONLY_HOST]}"
  if [[ "$host" == *:* && "$host" != \[*\] ]]; then
    host="[$host]"
  fi
  KEYONLY_TARGET="${KEYONLY_CONFIG[KEYONLY_USER]}@$host"
}

keyonly_prepare_runtime_dir() {
  local report_dir="${KEYONLY_CONFIG[KEYONLY_REPORT_DIR]}"
  mkdir -p -- "$report_dir" || return 20
  chmod 700 -- "$report_dir" || return 20
  if [[ -z "${KEYONLY_RUNTIME_DIR:-}" ]]; then
    KEYONLY_RUNTIME_DIR="$(mktemp -d "$report_dir/.runtime.XXXXXX")" || return 20
    chmod 700 -- "$KEYONLY_RUNTIME_DIR" || return 20
  fi
}

keyonly_prepare_known_hosts() {
  keyonly_resolve_ssh_commands || return $?
  keyonly_prepare_runtime_dir || {
    keyonly_transport_error 20 'could not create private runtime directory'
    return 20
  }

  local scan_file="$KEYONLY_RUNTIME_DIR/known_hosts.scan"
  local final_file="$KEYONLY_RUNTIME_DIR/known_hosts"
  local keygen_output fingerprint='' candidate fingerprint_line match_count=0
  : > "$scan_file"
  chmod 600 -- "$scan_file" || return 20
  if ! "$KEYONLY_KEYSCAN_EXE" \
      -p "${KEYONLY_CONFIG[KEYONLY_PORT]}" \
      -T "${KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS]}" \
      -t ed25519 "${KEYONLY_CONFIG[KEYONLY_HOST]}" > "$scan_file"; then
    rm -f -- "$scan_file"
    keyonly_transport_error 30 'host key could not be collected'
    return 30
  fi
  [[ -s "$scan_file" ]] || {
    rm -f -- "$scan_file"
    keyonly_transport_error 30 'host key scan returned no key'
    return 30
  }

  keygen_output="$("$KEYONLY_KEYGEN_EXE" -lf "$scan_file" 2>/dev/null)" || {
    rm -f -- "$scan_file"
    keyonly_transport_error 30 'host key fingerprint could not be calculated'
    return 30
  }
  while IFS= read -r fingerprint_line; do
    if [[ "$fingerprint_line" =~ (SHA256:[A-Za-z0-9+/]{43}=?)([[:space:]]|$) ]]; then
      candidate="${BASH_REMATCH[1]}"
      [[ -z "$fingerprint" || "$fingerprint" == "$candidate" ]] || { match_count=0; break; }
      fingerprint="$candidate"
      match_count=$((match_count + 1))
    else
      match_count=0
      break
    fi
  done <<< "$keygen_output"
  if (( match_count < 1 )); then
    rm -f -- "$scan_file"
    keyonly_transport_error 30 'host key fingerprint output was invalid'
    return 30
  fi
  if [[ "$fingerprint" != "${KEYONLY_CONFIG[KEYONLY_HOST_KEY_FINGERPRINT]}" ]]; then
    rm -f -- "$scan_file"
    keyonly_transport_error 30 'host key fingerprint mismatch'
    return 30
  fi

  mv -f -- "$scan_file" "$final_file" || return 20
  chmod 600 -- "$final_file" || return 20
  KEYONLY_KNOWN_HOSTS="$final_file"
}

keyonly_build_ssh_args() {
  [[ -n "${KEYONLY_KNOWN_HOSTS:-}" && -f "$KEYONLY_KNOWN_HOSTS" ]] || return 30
  KEYONLY_SSH_ARGS=(
    -p "${KEYONLY_CONFIG[KEYONLY_PORT]}"
    -i "${KEYONLY_CONFIG[KEYONLY_PRIVATE_KEY_PATH]}"
    -o IdentitiesOnly=yes
    -o StrictHostKeyChecking=yes
    -o "UserKnownHostsFile=$KEYONLY_KNOWN_HOSTS"
    -o "ConnectTimeout=${KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS]}"
    -o BatchMode=yes
    -o PreferredAuthentications=publickey
    -o PasswordAuthentication=no
    -o KbdInteractiveAuthentication=no
  )
}

keyonly_ssh() {
  keyonly_resolve_ssh_commands || return $?
  keyonly_build_ssh_args || return $?
  keyonly_target
  "$KEYONLY_SSH_EXE" "${KEYONLY_SSH_ARGS[@]}" "$KEYONLY_TARGET" "$@" || {
    keyonly_transport_error 40 'SSH command failed'
    return 40
  }
}

keyonly_ssh_tty() {
  keyonly_resolve_ssh_commands || return $?
  keyonly_build_ssh_args || return $?
  keyonly_target
  local status
  "$KEYONLY_SSH_EXE" -tt "${KEYONLY_SSH_ARGS[@]}" "$KEYONLY_TARGET" "$@" || {
    status=$?
    case "$status" in 20|30|40|50|60|70|80|81|90) return "$status" ;; 1) return 50 ;; *) return 40 ;; esac
  }
}

keyonly_build_bootstrap_args() {
  [[ -n "${KEYONLY_KNOWN_HOSTS:-}" && -f "$KEYONLY_KNOWN_HOSTS" ]] || return 30
  KEYONLY_BOOTSTRAP_ARGS=(
    -p "${KEYONLY_CONFIG[KEYONLY_PORT]}" -i "${KEYONLY_CONFIG[KEYONLY_PRIVATE_KEY_PATH]}"
    -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes
    -o "UserKnownHostsFile=$KEYONLY_KNOWN_HOSTS"
    -o "ConnectTimeout=${KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS]}"
    -o BatchMode=no -o 'PreferredAuthentications=publickey,password,keyboard-interactive'
  )
}

keyonly_ssh_bootstrap() {
  keyonly_resolve_ssh_commands || return $?
  keyonly_build_bootstrap_args || return $?
  keyonly_target
  "$KEYONLY_SSH_EXE" "${KEYONLY_BOOTSTRAP_ARGS[@]}" "$KEYONLY_TARGET" "$@" || return 40
}

keyonly_scp_bootstrap_to() {
  local local_path="$1" remote_path="$2"
  keyonly_resolve_ssh_commands || return $?
  keyonly_build_bootstrap_args || return $?
  keyonly_target
  local args=(
    -P "${KEYONLY_CONFIG[KEYONLY_PORT]}" -i "${KEYONLY_CONFIG[KEYONLY_PRIVATE_KEY_PATH]}"
    -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes
    -o "UserKnownHostsFile=$KEYONLY_KNOWN_HOSTS"
    -o "ConnectTimeout=${KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS]}"
    -o BatchMode=no -o 'PreferredAuthentications=publickey,password,keyboard-interactive'
  )
  "$KEYONLY_SCP_EXE" "${args[@]}" "$local_path" "$KEYONLY_TARGET:$remote_path" || return 40
}

keyonly_password_auth_rejected() {
  keyonly_resolve_ssh_commands || return $?
  [[ -n "${KEYONLY_KNOWN_HOSTS:-}" && -f "$KEYONLY_KNOWN_HOSTS" ]] || return 30
  keyonly_target
  local output status shell_errexit=0
  [[ $- == *e* ]] && shell_errexit=1
  set +e
  output="$("$KEYONLY_SSH_EXE" -v -p "${KEYONLY_CONFIG[KEYONLY_PORT]}" \
    -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$KEYONLY_KNOWN_HOSTS" \
    -o "ConnectTimeout=${KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS]}" \
    -o BatchMode=yes -o PubkeyAuthentication=no -o IdentityAgent=none \
    -o PreferredAuthentications=password,keyboard-interactive "$KEYONLY_TARGET" true 2>&1)"
  status=$?
  (( shell_errexit == 1 )) && set -e
  (( status != 0 )) || return 81
  grep -Eq 'Authentications that can continue: publickey([[:space:]]|$)|Permission denied \(publickey\)' <<< "$output" || return 81
}

keyonly_scp_to() {
  local local_path="$1" remote_path="$2"
  keyonly_resolve_ssh_commands || return $?
  [[ -n "${KEYONLY_KNOWN_HOSTS:-}" && -f "$KEYONLY_KNOWN_HOSTS" ]] || return 30
  keyonly_target
  local args=(
    -P "${KEYONLY_CONFIG[KEYONLY_PORT]}"
    -i "${KEYONLY_CONFIG[KEYONLY_PRIVATE_KEY_PATH]}"
    -o IdentitiesOnly=yes
    -o StrictHostKeyChecking=yes
    -o "UserKnownHostsFile=$KEYONLY_KNOWN_HOSTS"
    -o "ConnectTimeout=${KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS]}"
    -o BatchMode=yes
    -o PreferredAuthentications=publickey
    -o PasswordAuthentication=no
    -o KbdInteractiveAuthentication=no
  )
  "$KEYONLY_SCP_EXE" "${args[@]}" "$local_path" "$KEYONLY_TARGET:$remote_path" || {
    keyonly_transport_error 40 'SCP upload failed'
    return 40
  }
}
