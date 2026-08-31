#!/usr/bin/env bash
set -euo pipefail
PATH="/usr/bin:/bin:$PATH"

TEST_DIR="${BASH_SOURCE[0]%/*}"
ROOT="$(cd "$TEST_DIR/../.." && pwd -P)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
FAKE_ROOT="$TMP/root"
FAKE_BIN="$TMP/bin"
mkdir -p "$FAKE_ROOT/etc/ssh/sshd_config.d" "$FAKE_BIN" "$TMP/home/.ssh"
printf 'Include /etc/ssh/sshd_config.d/*.conf\n' > "$FAKE_ROOT/etc/ssh/sshd_config"
: > "$TMP/home/.ssh/authorized_keys"

cat > "$FAKE_BIN/sshd" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  -t) exit 0 ;;
  -T)
    printf '%s\n' \
      'pubkeyauthentication yes' \
      'passwordauthentication yes' \
      'kbdinteractiveauthentication no' \
      'authenticationmethods any'
    ;;
  *) exit 2 ;;
esac
EOF
cat > "$FAKE_BIN/systemctl" <<'EOF'
#!/usr/bin/env bash
[[ "${1:-}" == is-active ]] || exit 2
printf 'active\n'
EOF
chmod +x "$FAKE_BIN/sshd" "$FAKE_BIN/systemctl"

run_audit() {
  KEYONLY_TEST_MODE=1 \
  KEYONLY_TEST_ROOT="$FAKE_ROOT" \
  KEYONLY_TEST_BIN="$FAKE_BIN" \
  KEYONLY_TEST_HOME="$TMP/home" \
    "$ROOT/lib/remote/audit-linux.sh" --target-user operator
}

cp "$ROOT/tests/fixtures/os-release.ubuntu" "$FAKE_ROOT/etc/os-release"
ubuntu_output="$(run_audit)"
grep -qx 'TARGET_OS=ubuntu' <<< "$ubuntu_output"
grep -qx 'SERVICE_NAME=ssh.service' <<< "$ubuntu_output"
grep -qx 'SSHD_BIN=/usr/sbin/sshd' <<< "$ubuntu_output"
grep -qx 'INCLUDE_LAYOUT=supported' <<< "$ubuntu_output"
grep -qx 'AUTHORIZED_KEY_COUNT=0' <<< "$ubuntu_output"
if grep -Eq 'AAA[A-Za-z0-9+/]+' <<< "$ubuntu_output"; then
  echo 'audit leaked public-key material' >&2
  exit 1
fi

cp "$ROOT/tests/fixtures/os-release.rocky" "$FAKE_ROOT/etc/os-release"
rocky_output="$(run_audit)"
grep -qx 'TARGET_OS=rocky' <<< "$rocky_output"
grep -qx 'SERVICE_NAME=sshd.service' <<< "$rocky_output"
grep -qx 'SSHD_BIN=/sbin/sshd' <<< "$rocky_output"

printf 'ID=fedora\n' > "$FAKE_ROOT/etc/os-release"
if run_audit >/dev/null 2>&1; then
  echo 'unsupported target unexpectedly accepted' >&2
  exit 1
else
  [[ "$?" == 60 ]]
fi

printf 'Port 22\n' > "$FAKE_ROOT/etc/ssh/sshd_config"
cp "$ROOT/tests/fixtures/os-release.ubuntu" "$FAKE_ROOT/etc/os-release"
unsupported_layout="$(run_audit)"
grep -qx 'INCLUDE_LAYOUT=unsupported' <<< "$unsupported_layout"

echo REMOTE_AUDIT_TESTS_OK
