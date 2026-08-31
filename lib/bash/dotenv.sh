#!/usr/bin/env bash

declare -Ag KEYONLY_CONFIG=()
readonly KEYONLY_ALLOWED_KEYS='KEYONLY_HOST KEYONLY_PORT KEYONLY_USER KEYONLY_PRIVATE_KEY_PATH KEYONLY_PUBLIC_KEY_PATH KEYONLY_HOST_KEY_FINGERPRINT KEYONLY_TARGET_OS KEYONLY_SERVICE_NAME KEYONLY_BACKUP_ROOT KEYONLY_BACKUP_POLICY KEYONLY_REQUIRE_PUBLICKEY_ONLY KEYONLY_DISABLE_PASSWORD_AUTH KEYONLY_DISABLE_KBD_INTERACTIVE KEYONLY_REPORT_DIR KEYONLY_CONNECT_TIMEOUT_SECONDS'

keyonly_unquote_literal() {
  local value="$1"
  if [[ "$value" == \"*\" && "$value" == *\" ]]; then
    value="${value:1:${#value}-2}"
  elif [[ "$value" == \'*\' && "$value" == *\' ]]; then
    value="${value:1:${#value}-2}"
  elif [[ "$value" == \"* || "$value" == *\" || "$value" == \'* || "$value" == *\' ]]; then
    return 1
  fi
  KEYONLY_LITERAL="$value"
}

keyonly_apply_defaults() {
  : "${KEYONLY_CONFIG[KEYONLY_PORT]:=22}"
  : "${KEYONLY_CONFIG[KEYONLY_TARGET_OS]:=auto}"
  : "${KEYONLY_CONFIG[KEYONLY_SERVICE_NAME]:=auto}"
  : "${KEYONLY_CONFIG[KEYONLY_BACKUP_ROOT]:=/root/keyonly-ssh-backups}"
  : "${KEYONLY_CONFIG[KEYONLY_BACKUP_POLICY]:=keep}"
  : "${KEYONLY_CONFIG[KEYONLY_REQUIRE_PUBLICKEY_ONLY]:=true}"
  : "${KEYONLY_CONFIG[KEYONLY_DISABLE_PASSWORD_AUTH]:=true}"
  : "${KEYONLY_CONFIG[KEYONLY_DISABLE_KBD_INTERACTIVE]:=true}"
  : "${KEYONLY_CONFIG[KEYONLY_REPORT_DIR]:=.keyonly-ssh/reports}"
  : "${KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS]:=10}"
}

keyonly_resolve_local_paths() {
  local env_file="$1" env_parent='.' env_dir path_key value path_dir path_name
  if [[ "$env_file" == */* ]]; then
    env_parent="${env_file%/*}"
  fi
  env_dir="$(cd "$env_parent" && pwd -P)" || return 1
  for path_key in KEYONLY_PRIVATE_KEY_PATH KEYONLY_PUBLIC_KEY_PATH; do
    value="${KEYONLY_CONFIG[$path_key]}"
    if [[ "${value:0:2}" == $'\x7e/' ]]; then
      value="$HOME/${value:2}"
    elif [[ "$value" != /* ]]; then
      value="$env_dir/$value"
    fi
    path_dir="${value%/*}"
    path_name="${value##*/}"
    path_dir="$(cd "$path_dir" && pwd -P)" || return 1
    KEYONLY_CONFIG["$path_key"]="$path_dir/$path_name"
  done
}

validate_keyonly_config() {
  local required
  for required in KEYONLY_HOST KEYONLY_USER KEYONLY_PRIVATE_KEY_PATH KEYONLY_PUBLIC_KEY_PATH KEYONLY_HOST_KEY_FINGERPRINT; do
    [[ -n "${KEYONLY_CONFIG[$required]:-}" ]] || return 1
  done
  [[ "${KEYONLY_CONFIG[KEYONLY_PORT]}" =~ ^[0-9]+$ ]] || return 1
  (( KEYONLY_CONFIG[KEYONLY_PORT] >= 1 && KEYONLY_CONFIG[KEYONLY_PORT] <= 65535 )) || return 1
  [[ "${KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS]}" =~ ^[0-9]+$ ]] || return 1
  (( KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS] >= 1 && KEYONLY_CONFIG[KEYONLY_CONNECT_TIMEOUT_SECONDS] <= 120 )) || return 1
  [[ "${KEYONLY_CONFIG[KEYONLY_USER]}" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || return 1
  [[ "${KEYONLY_CONFIG[KEYONLY_HOST]}" =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*$ ]] || return 1
  [[ "${KEYONLY_CONFIG[KEYONLY_HOST_KEY_FINGERPRINT]}" =~ ^SHA256:[A-Za-z0-9+/]{43}=?$ ]] || return 1
  [[ " auto ubuntu rocky " == *" ${KEYONLY_CONFIG[KEYONLY_TARGET_OS]} "* ]] || return 1
  [[ " auto ssh sshd " == *" ${KEYONLY_CONFIG[KEYONLY_SERVICE_NAME]} "* ]] || return 1
  [[ " keep delete-on-success retain-latest " == *" ${KEYONLY_CONFIG[KEYONLY_BACKUP_POLICY]} "* ]] || return 1
  [[ "${KEYONLY_CONFIG[KEYONLY_BACKUP_ROOT]}" == /root/* && "${KEYONLY_CONFIG[KEYONLY_BACKUP_ROOT]}" != /root/ ]] || return 1
  local boolean_key
  for boolean_key in KEYONLY_REQUIRE_PUBLICKEY_ONLY KEYONLY_DISABLE_PASSWORD_AUTH KEYONLY_DISABLE_KBD_INTERACTIVE; do
    [[ "${KEYONLY_CONFIG[$boolean_key]}" == true || "${KEYONLY_CONFIG[$boolean_key]}" == false ]] || return 1
  done
  [[ -f "${KEYONLY_CONFIG[KEYONLY_PRIVATE_KEY_PATH]}" ]] || return 1
  [[ -f "${KEYONLY_CONFIG[KEYONLY_PUBLIC_KEY_PATH]}" ]] || return 1
}

load_keyonly_env() {
  local file="$1" line key value literal_dollar_paren=$'\x24(' literal_backtick=$'\x60' literal_dollar_brace=$'\x24{'
  [[ -f "$file" ]] || return 10
  KEYONLY_CONFIG=()
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*$ || "$line" =~ ^[[:space:]]*# ]] && continue
    [[ "$line" =~ ^([A-Z0-9_]+)=(.*)$ ]] || return 10
    key="${BASH_REMATCH[1]}"
    value="${BASH_REMATCH[2]}"
    [[ " $KEYONLY_ALLOWED_KEYS " == *" $key "* ]] || return 10
    [[ -z "${KEYONLY_CONFIG[$key]+x}" ]] || return 10
    [[ "$value" != *"$literal_dollar_paren"* && "$value" != *"$literal_backtick"* && "$value" != *"$literal_dollar_brace"* ]] || return 10
    keyonly_unquote_literal "$value" || return 10
    KEYONLY_CONFIG["$key"]="$KEYONLY_LITERAL"
  done < "$file"
  keyonly_apply_defaults
  keyonly_resolve_local_paths "$file" || return 10
  validate_keyonly_config || return 10
}
