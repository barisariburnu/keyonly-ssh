#!/usr/bin/env bash
set -euo pipefail
PATH="/usr/bin:/bin:$PATH"

TEST_DIR="${BASH_SOURCE[0]%/*}"
ROOT="$(cd "$TEST_DIR/../.." && pwd -P)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
FAKE_ROOT="$TMP/root"
FAKE_BIN="$TMP/bin"
STATE_DIR="$TMP/state"
mkdir -p "$FAKE_BIN" "$STATE_DIR"

cat > "$FAKE_BIN/sshd" <<'EOF'
#!/usr/bin/env bash
managed="$KEYONLY_TEST_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"
state="$KEYONLY_TEST_STATE"
case "${1:-}" in
  -t)
    if [[ "${KEYONLY_TEST_FAIL_POINT:-}" == syntax && ! -e "$state/syntax-fired" ]]; then
      : > "$state/syntax-fired"
      exit 1
    fi
    exit 0
    ;;
  -T)
    if [[ "${2:-}" == -ddd ]] && grep -qi '^match ' "$KEYONLY_TEST_ROOT/etc/ssh/sshd_config.d/50-platform.conf"; then
      printf '%s\n' "debug3: checking syntax for 'Match User other'" >&2
    fi
    if [[ "${2:-}" != -ddd && "${KEYONLY_TEST_FAIL_POINT:-}" == effective && ! -e "$state/effective-fired" ]]; then
      : > "$state/effective-fired"
      printf '%s\n' 'pubkeyauthentication yes' 'passwordauthentication yes' 'kbdinteractiveauthentication no' 'authenticationmethods any'
      exit 0
    fi
    pending="$KEYONLY_TEST_ROOT/run/keyonly-ssh/pending/candidate"
    if [[ -f "$managed" && -f "$pending" ]] && grep -q '^Include ' "$managed"; then
      managed="$pending"
    fi
    if [[ -f "$managed" ]] && grep -q '^AuthenticationMethods publickey$' "$managed"; then
      printf '%s\n' 'pubkeyauthentication yes' 'passwordauthentication no' 'kbdinteractiveauthentication no' 'authenticationmethods publickey'
    else
      printf '%s\n' 'pubkeyauthentication yes' 'passwordauthentication yes' 'kbdinteractiveauthentication no' 'authenticationmethods any'
    fi
    ;;
  *) exit 2 ;;
esac
EOF
cat > "$FAKE_BIN/systemctl" <<'EOF'
#!/usr/bin/env bash
state="$KEYONLY_TEST_STATE"
case "${1:-}" in
  reload)
    if [[ "${KEYONLY_TEST_FAIL_POINT:-}" == reload && ! -e "$state/reload-fired" ]]; then
      : > "$state/reload-fired"
      exit 1
    fi
    ;;
  is-active) printf 'active\n' ;;
  stop) printf '%s\n' "$2" > "$state/stopped-timer" ;;
  *) exit 2 ;;
esac
EOF
cat > "$FAKE_BIN/systemd-run" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == --quiet && "$2" == --unit=keyonly-ssh-* && "$3" == --on-active=* && "$4" == --on-unit-inactive=* ]] || exit 2
shift 4
printf '%s\n' "$@" > "$KEYONLY_TEST_STATE/timer-argv"
EOF
chmod +x "$FAKE_BIN/sshd" "$FAKE_BIN/systemctl" "$FAKE_BIN/systemd-run"

reset_fixture() {
  rm -rf -- "$FAKE_ROOT" "$STATE_DIR"
  mkdir -p "$FAKE_ROOT/etc/ssh/sshd_config.d" "$STATE_DIR"
  printf 'Include /etc/ssh/sshd_config.d/*.conf\n' > "$FAKE_ROOT/etc/ssh/sshd_config"
  printf '# original managed file\nPasswordAuthentication yes\n' > "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"
  printf 'UsePAM yes\n' > "$FAKE_ROOT/etc/ssh/sshd_config.d/50-platform.conf"
}

run_remote() {
  local script="$1"
  shift
  KEYONLY_TEST_MODE=1 KEYONLY_TEST_ROOT="$FAKE_ROOT" KEYONLY_TEST_BIN="$FAKE_BIN" KEYONLY_TEST_STATE="$STATE_DIR" \
    bash "$ROOT/lib/remote/$script" "$@"
}

apply_args=(--service sshd.service --sshd-bin /sbin/sshd --backup-root /root/keyonly-test-backups)
reset_fixture
printf 'Match User other\n    PasswordAuthentication yes\n' >> "$FAKE_ROOT/etc/ssh/sshd_config.d/50-platform.conf"
if run_remote apply-linux.sh "${apply_args[@]}" >/dev/null 2>&1; then
  echo 'conditional password policy unexpectedly accepted' >&2
  exit 1
fi
grep -qx 'PasswordAuthentication yes' "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"

for fail_point in syntax effective reload; do
  reset_fixture
  before="$(sha256sum "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" | awk '{print $1}')"
  export KEYONLY_TEST_FAIL_POINT="$fail_point"
  if run_remote apply-linux.sh "${apply_args[@]}" >/dev/null 2>&1; then
    echo "$fail_point failure unexpectedly succeeded" >&2
    exit 1
  fi
  after="$(sha256sum "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" | awk '{print $1}')"
  [[ "$after" == "$before" ]]
  unset KEYONLY_TEST_FAIL_POINT
done

reset_fixture
rm -f "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"
export KEYONLY_TEST_FAIL_POINT=syntax
if run_remote apply-linux.sh "${apply_args[@]}" >/dev/null 2>&1; then
  echo 'new-file syntax failure unexpectedly succeeded' >&2
  exit 1
fi
[[ ! -e "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" ]]
unset KEYONLY_TEST_FAIL_POINT

transaction_id=0123456789ab
reset_fixture
run_remote apply-linux.sh "${apply_args[@]}" --transaction-id "$transaction_id" >/dev/null
grep -qx 'PasswordAuthentication no' "$FAKE_ROOT/run/keyonly-ssh/pending/candidate"
grep -qx 'PasswordAuthentication yes' "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"
if run_remote finish-linux.sh commit fedcba987654 >/dev/null 2>&1; then
  echo 'unrelated transaction committed the pending policy' >&2
  exit 1
fi
mapfile -t recovery_command < "$STATE_DIR/timer-argv"
KEYONLY_TEST_MODE=1 KEYONLY_TEST_ROOT="$FAKE_ROOT" KEYONLY_TEST_STATE="$STATE_DIR" "${recovery_command[@]}"
grep -qx 'PasswordAuthentication yes' "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"
[[ ! -e "$FAKE_ROOT/run/keyonly-ssh/pending" ]]

reset_fixture
staged="$(run_remote apply-linux.sh "${apply_args[@]}" --transaction-id "$transaction_id")"
pending_backup="$(awk -F= '$1 == "BACKUP_ID" {print $2}' <<< "$staged")"
if run_remote backup-linux.sh delete --backup-root /root/keyonly-test-backups --backup-id "$pending_backup" --confirmed >/dev/null 2>&1; then
  echo 'backup cleanup removed a pending transaction backup' >&2
  exit 1
fi
# The candidate is on a volatile filesystem. Without it the wrapper must
# still contain the previous policy, as it would after boot.
rm -f -- "$FAKE_ROOT/run/keyonly-ssh/pending/candidate"
grep -qx 'PasswordAuthentication yes' "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"
run_remote rollback-linux.sh "${apply_args[@]}" --backup-id "$pending_backup" | grep -qx 'ROLLBACK_STATUS=success'
[[ ! -e "$FAKE_ROOT/run/keyonly-ssh/pending" ]]

reset_fixture
run_remote apply-linux.sh "${apply_args[@]}" --transaction-id "$transaction_id" >/dev/null
run_remote finish-linux.sh commit "$transaction_id"
grep -qx "keyonly-ssh-$transaction_id.timer" "$STATE_DIR/stopped-timer"
grep -qx 'PasswordAuthentication no' "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"
[[ ! -e "$FAKE_ROOT/run/keyonly-ssh/pending" ]]

reset_fixture
original_hash="$(sha256sum "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" | awk '{print $1}')"
apply_output="$(run_remote apply-linux.sh "${apply_args[@]}")"
grep -qx 'APPLY_STATUS=success' <<< "$apply_output"
grep -qx 'PUBKEY_AUTH=yes' <<< "$apply_output"
grep -qx 'PASSWORD_AUTH=no' <<< "$apply_output"
grep -qx 'KBD_INTERACTIVE_AUTH=no' <<< "$apply_output"
grep -qx 'AUTHENTICATION_METHODS=publickey' <<< "$apply_output"
grep -qx 'SERVICE_ACTIVE=active' <<< "$apply_output"
grep -qx 'SSHD_SYNTAX=ok' <<< "$apply_output"
backup_id="$(awk -F= '$1 == "BACKUP_ID" {print $2}' <<< "$apply_output")"
[[ "$backup_id" =~ ^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$ ]]

verify_output="$(run_remote verify-linux.sh --service sshd.service --sshd-bin /sbin/sshd)"
grep -qx 'VERIFY_STATUS=success' <<< "$verify_output"

printf 'tampered\n' > "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"
rollback_output="$(run_remote rollback-linux.sh "${apply_args[@]}" --backup-id "$backup_id")"
grep -qx 'ROLLBACK_STATUS=success' <<< "$rollback_output"
restored_hash="$(sha256sum "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" | awk '{print $1}')"
[[ "$restored_hash" == "$original_hash" ]]

printf 'changed-before-tamper-test\n' > "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf"
before_rejected_rollback="$(sha256sum "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" | awk '{print $1}')"
printf 'corrupt-backup\n' >> "$FAKE_ROOT/root/keyonly-test-backups/$backup_id/files/etc/ssh/sshd_config"
if run_remote rollback-linux.sh "${apply_args[@]}" --backup-id "$backup_id" >/dev/null 2>&1; then
  echo 'tampered backup unexpectedly accepted' >&2
  exit 1
fi
after_rejected_rollback="$(sha256sum "$FAKE_ROOT/etc/ssh/sshd_config.d/00-keyonly-ssh.conf" | awk '{print $1}')"
[[ "$after_rejected_rollback" == "$before_rejected_rollback" ]]

echo REMOTE_TRANSACTION_TESTS_OK
