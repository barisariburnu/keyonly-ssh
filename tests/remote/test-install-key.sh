#!/usr/bin/env bash
set -euo pipefail
PATH="/usr/bin:/bin:$PATH"

TEST_DIR="${BASH_SOURCE[0]%/*}"
ROOT="$(cd "$TEST_DIR/../.." && pwd -P)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
TARGET_USER='operator'
TARGET_HOME="$TMP/home"
mkdir -p "$TARGET_HOME"
TEST_KEYGEN_BIN=''
if [[ "${KEYONLY_FORCE_FAKE_KEYGEN:-0}" == 1 ]]; then
  TEST_KEYGEN_BIN="$TMP/bin"
  mkdir -p "$TEST_KEYGEN_BIN"
  cat > "$TEST_KEYGEN_BIN/ssh-keygen" <<'EOF'
#!/usr/bin/env bash
[[ "${1:-}" == -lf ]] || exit 2
printf '256 SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA keyonly-test (ED25519)\n'
EOF
  chmod +x "$TEST_KEYGEN_BIN/ssh-keygen"
  printf '%s %s %s\n' 'ssh-ed25519' 'AAAA''TESTKEY' 'keyonly-test' > "$TMP/key.pub"
else
  ssh-keygen -q -t ed25519 -N '' -C 'keyonly-test' -f "$TMP/key"
fi

run_install() {
  local upload="$1"
  KEYONLY_TEST_MODE=1 KEYONLY_TEST_HOME="$TARGET_HOME" KEYONLY_TEST_BIN="$TEST_KEYGEN_BIN" \
    "$ROOT/lib/remote/install-key-linux.sh" --uploaded-key "$upload" --target-user "$TARGET_USER"
}

cp "$TMP/key.pub" "$TARGET_HOME/.keyonly-upload.one"
run_install "$TARGET_HOME/.keyonly-upload.one"
[[ ! -e "$TARGET_HOME/.keyonly-upload.one" ]]
case "$(uname -s)" in
  MINGW*|MSYS*) ;;
  *)
    [[ "$(stat -c '%a' "$TARGET_HOME/.ssh")" == 700 ]]
    [[ "$(stat -c '%a' "$TARGET_HOME/.ssh/authorized_keys")" == 600 ]]
    ;;
esac
[[ "$(grep -c '^' "$TARGET_HOME/.ssh/authorized_keys")" == 1 ]]

cp "$TMP/key.pub" "$TARGET_HOME/.keyonly-upload.two"
run_install "$TARGET_HOME/.keyonly-upload.two"
[[ ! -e "$TARGET_HOME/.keyonly-upload.two" ]]
[[ "$(grep -c '^' "$TARGET_HOME/.ssh/authorized_keys")" == 1 ]]

restricted="$TARGET_HOME/.ssh/authorized_keys"
printf 'restrict,command="printf allowed" %s\n' "$(cat "$TMP/key.pub")" > "$restricted"
awk '{print $1, $2, "changed-comment"}' "$TMP/key.pub" > "$TARGET_HOME/.keyonly-upload.restricted"
run_install "$TARGET_HOME/.keyonly-upload.restricted" | grep -qx 'KEY_STATUS=present'
[[ "$(grep -c '^' "$restricted")" == 1 ]]
grep -q '^restrict,command=' "$restricted"

printf 'not-a-public-key\n' > "$TARGET_HOME/.keyonly-upload.bad"
if run_install "$TARGET_HOME/.keyonly-upload.bad" >/dev/null 2>&1; then
  echo 'malformed key unexpectedly accepted' >&2
  exit 1
else
  [[ "$?" == 20 ]]
fi
[[ ! -e "$TARGET_HOME/.keyonly-upload.bad" ]]

{
  cat "$TMP/key.pub"
  cat "$TMP/key.pub"
} > "$TARGET_HOME/.keyonly-upload.multiline"
if run_install "$TARGET_HOME/.keyonly-upload.multiline" >/dev/null 2>&1; then
  echo 'multiline key unexpectedly accepted' >&2
  exit 1
else
  [[ "$?" == 20 ]]
fi
[[ ! -e "$TARGET_HOME/.keyonly-upload.multiline" ]]

case "$(uname -s)" in
  MINGW*|MSYS*) ;;
  *)
    ln -s "$TMP/key.pub" "$TARGET_HOME/.keyonly-upload.link"
    if run_install "$TARGET_HOME/.keyonly-upload.link" >/dev/null 2>&1; then
      echo 'symlink upload unexpectedly accepted' >&2
      exit 1
    else
      [[ "$?" == 20 ]]
    fi
    ;;
esac

echo REMOTE_INSTALL_KEY_TESTS_OK
