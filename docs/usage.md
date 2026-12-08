# Usage

## Safe operating sequence

Keep a privileged server session open. Verify the host fingerprint independently, create `.env`, run `audit`, and inspect the reported OS, service, include layout, and effective authentication. If the key is not installed, run `install-key`; OpenSSH may request the current account password and key passphrase directly. Then run `harden`, open a completely new terminal, and test normal SSH before closing the retained session.

```powershell
.\bin\keyonly-ssh.ps1 audit --env-file .env
.\bin\keyonly-ssh.ps1 install-key --env-file .env
.\bin\keyonly-ssh.ps1 harden --env-file .env
.\bin\keyonly-ssh.ps1 verify --env-file .env --json
```

```bash
./bin/keyonly-ssh.sh audit --env-file .env
./bin/keyonly-ssh.sh install-key --env-file .env
./bin/keyonly-ssh.sh harden --env-file .env
./bin/keyonly-ssh.sh verify --env-file .env --json
```

`apply` and `harden` commit the change after a fresh key login and a probe that requires the server to offer only `publickey`. A failed probe triggers rollback. If the client loses access, a server-side timer attempts rollback after five minutes. `verify` runs the same login probes and checks the server policy without changing it. Reports are written beneath `KEYONLY_REPORT_DIR`. JSON contains the same sanitized summary.

The staged policy is stored in `/run`. A reboot before confirmation uses the previous policy. Targets with active `Match` blocks or custom listener startup options require manual review. SSH and SCP use the dedicated host pin and bypass the local OpenSSH profile, including aliases and connection sharing. Use a directly reachable hostname or IP address.

## Backup cleanup and automation

Use `keep` until operational acceptance. With `delete-on-success`, `harden` displays the exact backup ID and requires that ID; with `retain-latest`, it requires `DELETE OLD BACKUPS`. `--yes` supplies only this deletion confirmation after all gates and the local report succeed. `cleanup-backups` reapplies the configured policy; `keep` is a no-op.

## Rollback

Keep the current privileged session open and run:

```powershell
.\bin\keyonly-ssh.ps1 rollback --env-file .env --backup-id 20260831-091638-a1b2c3
```

```bash
./bin/keyonly-ssh.sh rollback --env-file .env --backup-id 20260831-091638-a1b2c3
```

The manifest, ID, hashes, canonical containment, and symlink absence are checked before restoration. Rollback may restore password authentication, but never assume it did; test a fresh connection first. Encrypted keys should be loaded into the platform `ssh-agent` for unattended runs. Do not attempt unattended password or sudo injection.
