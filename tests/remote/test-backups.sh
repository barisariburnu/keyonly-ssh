#!/usr/bin/env bash
set -euo pipefail
PATH="/usr/bin:/bin:$PATH"

TEST_DIR="${BASH_SOURCE[0]%/*}"
ROOT="$(cd "$TEST_DIR/../.." && pwd -P)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
FAKE_ROOT="$TMP/root"
BACKUP_ROOT="$FAKE_ROOT/root/keyonly-test-backups"
mkdir -p "$BACKUP_ROOT"

create_backup() {
  local id="$1" directory="$BACKUP_ROOT/$1" hash
  mkdir -p "$directory/files/etc/ssh"
  printf 'Port 22\n' > "$directory/files/etc/ssh/sshd_config"
  hash="$(sha256sum "$directory/files/etc/ssh/sshd_config" | awk '{print $1}')"
  {
    printf 'KEYONLY_SSH_BACKUP\t1\t%s\n' "$id"
    printf 'PRESENT\t%s\tetc/ssh/sshd_config\n' "$hash"
    printf 'ABSENT\t-\tetc/ssh/sshd_config.d/00-keyonly-ssh.conf\n'
  } > "$directory/manifest.tsv"
  chmod 700 "$directory"
  chmod 600 "$directory/manifest.tsv"
}

run_backup() {
  KEYONLY_TEST_MODE=1 KEYONLY_TEST_ROOT="$FAKE_ROOT" \
    "$ROOT/lib/remote/backup-linux.sh" "$@"
}

old_id='20260830-010203-a1b2c3'
new_id='20260831-010203-d4e5f6'
create_backup "$old_id"
create_backup "$new_id"
list_output="$(run_backup list --backup-root /root/keyonly-test-backups)"
grep -qx "BACKUP_ID=$old_id" <<< "$list_output"
grep -qx "BACKUP_ID=$new_id" <<< "$list_output"

if run_backup delete --backup-root /root/keyonly-test-backups --backup-id "$old_id" >/dev/null 2>&1; then
  echo 'unconfirmed delete unexpectedly succeeded' >&2
  exit 1
fi
[[ -d "$BACKUP_ROOT/$old_id" && -d "$BACKUP_ROOT/$new_id" ]]

run_backup delete --backup-root /root/keyonly-test-backups --backup-id "$old_id" --confirmed >/dev/null
[[ ! -e "$BACKUP_ROOT/$old_id" && -d "$BACKUP_ROOT/$new_id" ]]

create_backup "$old_id"
run_backup retain-latest --backup-root /root/keyonly-test-backups --confirmed >/dev/null
[[ ! -e "$BACKUP_ROOT/$old_id" && -d "$BACKUP_ROOT/$new_id" ]]

for invalid_id in '' '../outside' '20260831-010203-ABCDEF' 'not-an-id'; do
  if run_backup delete --backup-root /root/keyonly-test-backups --backup-id "$invalid_id" --confirmed >/dev/null 2>&1; then
    echo "invalid ID unexpectedly accepted: $invalid_id" >&2
    exit 1
  fi
done
if run_backup list --backup-root /root >/dev/null 2>&1; then
  echo 'root backup path unexpectedly accepted' >&2
  exit 1
fi
if run_backup list --backup-root /tmp/outside >/dev/null 2>&1; then
  echo 'outside backup path unexpectedly accepted' >&2
  exit 1
fi

case "$(uname -s)" in
  MINGW*|MSYS*) ;;
  *)
    create_backup "$old_id"
    ln -s /tmp "$BACKUP_ROOT/$old_id/files/link"
    if run_backup retain-latest --backup-root /root/keyonly-test-backups --confirmed >/dev/null 2>&1; then
      echo 'symlink-bearing backup unexpectedly accepted' >&2
      exit 1
    fi
    [[ -d "$BACKUP_ROOT/$old_id" && -d "$BACKUP_ROOT/$new_id" ]]
    ;;
esac

echo REMOTE_BACKUP_TESTS_OK
