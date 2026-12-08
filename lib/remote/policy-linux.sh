#!/usr/bin/env bash

# sshd reports parsed Match blocks, including those in nested Include files.
# A global configuration dump cannot prove the policy for every Match context.
keyonly_check_unconditional_policy() {
  local trace
  trace="$(LC_ALL=C "$1" -T -ddd 2>&1 >/dev/null)" || return 1
  if grep -Ei 'checking (syntax for .Match[[:space:]]|match for)' <<< "$trace" >/dev/null; then
    return 1
  fi
}

# Bind the policy check to the listener which accepted this SSH session.
# Startup options can select another config file or override its auth rules.
keyonly_check_live_service() {
  local systemctl_exec="$1" service="$2" daemon="$3" pid parent executable
  local -a startup
  pid="$("$systemctl_exec" show --property=MainPID --value "$service")" || return 1
  [[ "$pid" =~ ^[1-9][0-9]*$ ]] || return 1
  executable="$(readlink -f "/proc/$pid/exe")" || return 1
  [[ "$executable" == "$(readlink -f "$daemon")" ]] || return 1
  mapfile -d '' -t startup < "/proc/$pid/cmdline" || return 1
  case "${startup[0]:-}" in
    'sshd: /usr/sbin/sshd -D [listener]'*|'sshd: /sbin/sshd -D [listener]'*) ;;
    /usr/sbin/sshd|/sbin/sshd)
      [[ "${#startup[@]}" == 2 && "${startup[1]}" == -D ]] || return 1 ;;
    *) return 1 ;;
  esac
  parent="$PPID"
  while [[ "$parent" =~ ^[1-9][0-9]*$ ]] && (( parent > 1 )); do
    [[ "$parent" != "$pid" ]] || return 0
    parent="$(awk '/^PPid:/ {print $2}' "/proc/$parent/status")" || return 1
  done
  return 1
}
