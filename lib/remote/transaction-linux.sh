#!/usr/bin/env bash

keyonly_transaction_lock() {
  local runtime="$1"
  [[ ! -L "$runtime" ]] || return 1
  mkdir -p -- "${runtime%/*}" || return 1
  if [[ ! -d "$runtime" ]]; then
    mkdir -m 700 -- "$runtime" 2>/dev/null || [[ -d "$runtime" ]] || return 1
  fi
  if [[ "${KEYONLY_TEST_MODE:-0}" != 1 ]]; then
    [[ "$(stat -c '%u:%a' -- "$runtime")" == 0:700 ]] || return 1
    local lock_fd
    exec {lock_fd}>"$runtime/lock" || return 1
    flock -x "$lock_fd" || return 1
    # The descriptor remains open for the lifetime of this helper process.
  fi
}

keyonly_finish_locked() {
  local runtime="$1" managed="$2" systemctl_exec="$3" transaction_id="$4" action="$5"
  local pending="$runtime/pending" unit="keyonly-ssh-$4" service sshd_exec temporary completed
  if [[ ! -d "$pending" || "$(< "$pending/id")" != "$transaction_id" ]]; then
    [[ "$action" == abort ]] || return 1
    "$systemctl_exec" stop "$unit.timer" >/dev/null 2>&1 || true
    rm -f -- "$runtime/recover-$transaction_id.sh"
    return
  fi
  service="$(< "$pending/service")"
  sshd_exec="$(< "$pending/sshd")"
  [[ "$service" == ssh.service || "$service" == sshd.service ]] && [[ -x "$sshd_exec" ]] || return 1

  if [[ "$action" == commit ]]; then
    [[ -f "$managed" && ! -L "$managed" ]] && cmp -s "$managed" "$pending/wrapper" || return 1
    temporary="$(mktemp "${managed%/*}/.keyonly-commit.XXXXXX")" || return 1
    if ! cp -p -- "$pending/candidate" "$temporary" || ! mv -fT -- "$temporary" "$managed"; then
      rm -f -- "$temporary"
      return 1
    fi
    if [[ "${KEYONLY_TEST_MODE:-0}" != 1 ]] && command -v restorecon >/dev/null; then
      restorecon -- "$managed" || return 1
    fi
    "$sshd_exec" -t || return 1
    "$systemctl_exec" stop "$unit.timer" || return 1
  else
    if [[ -f "$managed" && ! -L "$managed" ]] && { cmp -s "$managed" "$pending/wrapper" || cmp -s "$managed" "$pending/candidate"; }; then
      if [[ -f "$pending/before" ]]; then
        temporary="$(mktemp "${managed%/*}/.keyonly-restore.XXXXXX")" || return 1
        if ! cp -p -- "$pending/before" "$temporary" || ! mv -fT -- "$temporary" "$managed"; then
          rm -f -- "$temporary"
          return 1
        fi
      else
        rm -f -- "$managed" || return 1
      fi
    elif [[ -f "$pending/before" ]]; then
      # Recover only our own change, or retry a reload after an earlier restore.
      [[ -f "$managed" && ! -L "$managed" ]] && cmp -s "$managed" "$pending/before" || return 1
    else
      [[ ! -e "$managed" && ! -L "$managed" ]] || return 1
    fi
    "$sshd_exec" -t || return 1
    "$systemctl_exec" reload "$service" || return 1
    [[ "$("$systemctl_exec" is-active "$service")" == active ]] || return 1
    "$systemctl_exec" stop "$unit.timer" >/dev/null 2>&1 || true
  fi
  completed="$runtime/completed-$transaction_id"
  mv -T -- "$pending" "$completed" || return 1
  rm -f -- "$completed/id" "$completed/service" "$completed/sshd" "$completed/backup-id" \
    "$completed/wrapper" "$completed/candidate" "$completed/before" "$runtime/recover-$transaction_id.sh" || return 1
  rmdir -- "$completed"
}

keyonly_finish_transaction() {
  local runtime="$1"
  keyonly_transaction_lock "$runtime" || return 1
  keyonly_finish_locked "$@"
}
