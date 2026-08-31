#!/usr/bin/env bash
set -euo pipefail
PATH="/usr/bin:/bin:$PATH"

TEST_DIR="${BASH_SOURCE[0]%/*}"
ROOT="$(cd "$TEST_DIR/../.." && pwd -P)"
source "$ROOT/lib/bash/dotenv.sh"

load_keyonly_env "$ROOT/tests/fixtures/env/valid.env"
[[ "${KEYONLY_CONFIG[KEYONLY_PORT]}" == 22 ]]
[[ "${KEYONLY_CONFIG[KEYONLY_BACKUP_POLICY]}" == keep ]]
[[ "${KEYONLY_CONFIG[KEYONLY_PRIVATE_KEY_PATH]}" == *'client key' ]]

(
  cd "$ROOT/tests/fixtures/env"
  load_keyonly_env valid.env
  [[ "${KEYONLY_CONFIG[KEYONLY_PUBLIC_KEY_PATH]}" == *'client key.pub' ]]
)

if load_keyonly_env "$ROOT/tests/fixtures/env/injection.env"; then
  echo 'injection fixture unexpectedly accepted' >&2
  exit 1
fi

expect_reject() {
  local name="$1" content="$2" candidate
  candidate="$ROOT/tests/fixtures/env/.reject-$name.env"
  printf '%s\n' "$content" > "$candidate"
  if load_keyonly_env "$candidate"; then
    rm -f "$candidate"
    echo "$name unexpectedly accepted" >&2
    exit 1
  fi
  rm -f "$candidate"
}

base="$(cat "$ROOT/tests/fixtures/env/valid.env")"
expect_reject duplicate "$base"$'\nKEYONLY_PORT=2222'
expect_reject unknown "$base"$'\nKEYONLY_SSH_PASSWORD=secret'
expect_reject port "${base/KEYONLY_PORT=22/KEYONLY_PORT=70000}"
expect_reject boolean "${base/KEYONLY_REQUIRE_PUBLICKEY_ONLY=true/KEYONLY_REQUIRE_PUBLICKEY_ONLY=yes}"
expect_reject backup-root "${base/KEYONLY_BACKUP_ROOT=\/root\/keyonly-ssh-backups/KEYONLY_BACKUP_ROOT=\/tmp\/backups}"

echo BASH_DOTENV_TESTS_OK
