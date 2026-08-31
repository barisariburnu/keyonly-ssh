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
    if [[ "${KEYONLY_TEST_FAIL_POINT:-}" == effective && ! -e "$state/effective-fired" ]]; then
      : > "$state/effective-fired"
      printf '%s\n' 'pubkeyauthentication yes' 'passwordauthentication yes' 'kbdinteractiveauthentication no' 'authenticationmethods any'
      exit 0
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
  *) exit 2 ;;
esac
EOF
chmod +x "$FAKE_BIN/sshd" "$FAKE_BIN/systemctl"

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
    "$ROOT/lib/remote/$script" "$@"
}

apply_args=(--service sshd.service --sshd-bin /sbin/sshd --backup-root /root/keyonly-test-backups)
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
