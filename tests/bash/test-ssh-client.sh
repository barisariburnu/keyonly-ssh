#!/usr/bin/env bash
set -euo pipefail
PATH="/usr/bin:/bin:$PATH"

TEST_DIR="${BASH_SOURCE[0]%/*}"
ROOT="$(cd "$TEST_DIR/../.." && pwd -P)"
TMP="$(mktemp -d)"
trap '/usr/bin/rm -rf -- "$TMP"' EXIT
FAKE_BIN="$TMP/fake bin"
FAKE_LOG="$TMP/argv.log"
mkdir -p "$FAKE_BIN" "$TMP/reports"
export KEYONLY_FAKE_LOG="$FAKE_LOG"

cat > "$FAKE_BIN/ssh-keyscan" <<'EOF'
#!/usr/bin/env bash
printf 'ssh-keyscan' >> "$KEYONLY_FAKE_LOG"
printf ' <%s>' "$@" >> "$KEYONLY_FAKE_LOG"
printf '\n' >> "$KEYONLY_FAKE_LOG"
printf '[example.test]:2222 ssh-ed25519 AAAATESTKEY\n'
EOF
cat > "$FAKE_BIN/ssh-keygen" <<'EOF'
#!/usr/bin/env bash
printf 'ssh-keygen' >> "$KEYONLY_FAKE_LOG"
printf ' <%s>' "$@" >> "$KEYONLY_FAKE_LOG"
printf '\n' >> "$KEYONLY_FAKE_LOG"
printf '256 SHA256:IkQdFaywP29Ky/qMCXR2RnUGC6HzGOF0CzogHC/wAlA example.test (ED25519)\n'
EOF
for command_name in ssh scp; do
  cat > "$FAKE_BIN/$command_name" <<'EOF'
#!/usr/bin/env bash
name="${0##*/}"
printf '%s' "$name" >> "$KEYONLY_FAKE_LOG"
printf ' <%s>' "$@" >> "$KEYONLY_FAKE_LOG"
printf '\n' >> "$KEYONLY_FAKE_LOG"
if [[ "$name" == ssh && " $* " == *' PubkeyAuthentication=no '* ]]; then
  printf 'operator@example.test: Permission denied (%s).\r\n' "${KEYONLY_FAKE_METHODS:-publickey}" >&2
  exit 255
fi
EOF
  chmod +x "$FAKE_BIN/$command_name"
done
chmod +x "$FAKE_BIN/ssh-keyscan" "$FAKE_BIN/ssh-keygen"

PATH="$FAKE_BIN:/usr/bin:/bin"
source "$ROOT/lib/bash/ssh-client.sh"
declare -Ag KEYONLY_CONFIG=(
  [KEYONLY_HOST]='example.test'
  [KEYONLY_PORT]='2222'
  [KEYONLY_USER]='operator'
  [KEYONLY_PRIVATE_KEY_PATH]="$ROOT/tests/fixtures/files/client key"
  [KEYONLY_PUBLIC_KEY_PATH]="$ROOT/tests/fixtures/files/client key.pub"
  [KEYONLY_HOST_KEY_FINGERPRINT]='SHA256:IkQdFaywP29Ky/qMCXR2RnUGC6HzGOF0CzogHC/wAlA'
  [KEYONLY_REPORT_DIR]="$TMP/reports"
  [KEYONLY_CONNECT_TIMEOUT_SECONDS]='7'
)

keyonly_prepare_known_hosts
[[ -f "$KEYONLY_KNOWN_HOSTS" ]]
case "$(uname -s)" in
  MINGW*|MSYS*) ;;
  *) [[ "$(stat -c '%a' "$KEYONLY_KNOWN_HOSTS")" == 600 ]] ;;
esac
keyonly_ssh 'printf PRECHECK_OK'
keyonly_scp_to "$ROOT/tests/fixtures/files/client key.pub" '/tmp/key with spaces.pub'

grep -Fq -- 'ssh-keyscan <-p> <2222> <-T> <7> <-t> <ed25519> <example.test>' "$FAKE_LOG"
grep -Fq -- '<StrictHostKeyChecking=yes>' "$FAKE_LOG"
[[ "$(grep -cE '^(ssh|scp) .*<-F>.*<GlobalKnownHostsFile=none>.*<ControlPath=none>.*<HostKeyAlgorithms=ssh-ed25519>' "$FAKE_LOG")" == 2 ]]
grep -Fq -- '<IdentitiesOnly=yes>' "$FAKE_LOG"
grep -Fq -- '<BatchMode=yes>' "$FAKE_LOG"
grep -Fq -- '<PreferredAuthentications=publickey>' "$FAKE_LOG"
grep -Fq -- '<PasswordAuthentication=no>' "$FAKE_LOG"
grep -Fq -- "<$ROOT/tests/fixtures/files/client key>" "$FAKE_LOG"
grep -Fq -- '<operator@example.test:/tmp/key with spaces.pub>' "$FAKE_LOG"
keyonly_password_auth_rejected
if KEYONLY_FAKE_METHODS=publickey,password keyonly_password_auth_rejected; then
  echo 'probe accepted an advertised password method' >&2
  exit 1
fi

KEYONLY_CONFIG[KEYONLY_HOST]='2001:db8::10'
keyonly_ssh true
grep -Fq -- '<operator@[2001:db8::10]>' "$FAKE_LOG"

KEYONLY_CONFIG[KEYONLY_HOST_KEY_FINGERPRINT]='SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
if keyonly_prepare_known_hosts; then
  echo 'fingerprint mismatch unexpectedly accepted' >&2
  exit 1
else
  [[ "$?" == 30 ]]
fi

MISSING_BIN="$TMP/missing"
mkdir -p "$MISSING_BIN"
for command_name in ssh ssh-keyscan ssh-keygen; do
  cp "$FAKE_BIN/$command_name" "$MISSING_BIN/$command_name"
done
PATH="$MISSING_BIN"
if keyonly_prepare_known_hosts; then
  echo 'missing scp unexpectedly accepted' >&2
  exit 1
else
  [[ "$?" == 20 ]]
fi

echo BASH_SSH_CLIENT_TESTS_OK
