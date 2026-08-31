# KeyOnly SSH

KeyOnly SSH safely converts supported Ubuntu and Rocky Linux OpenSSH servers to public-key-only authentication. Equivalent PowerShell and Bash clients verify the host fingerprint, prove a fresh key login, create a root-only backup, apply an atomic drop-in, reload SSH, and prove password-only authentication is rejected.

> Keep an existing privileged session open until `harden` and a separate manual login both succeed. A wrong key or fingerprint can lock you out.

[Türkçe](README.tr.md) · [Configuration](docs/configuration.md) · [Usage](docs/usage.md) · [Security](docs/security.md) · [Troubleshooting](docs/troubleshooting.md)

## Support matrix

| Role | Supported systems |
|---|---|
| Client | Windows PowerShell 5.1/7; CachyOS, Ubuntu, Rocky with Bash 4.4+ |
| Target | Ubuntu or Rocky Linux using systemd and OpenSSH |

Prerequisites are OpenSSH `ssh`, `scp`, `ssh-keyscan`, `ssh-keygen`; Bash or PowerShell; a verified ED25519 host fingerprint; an existing SSH key pair; and sudo on the target. Passwords, sudo passwords, and key passphrases are entered only in native prompts.

## Five-minute start

```powershell
Copy-Item .env.example .env
# Edit only non-secret values, then:
.\bin\keyonly-ssh.ps1 audit --env-file .env
.\bin\keyonly-ssh.ps1 harden --env-file .env
```

```bash
cp .env.example .env
# Edit only non-secret values, then:
./bin/keyonly-ssh.sh audit --env-file .env
./bin/keyonly-ssh.sh harden --env-file .env
```

Obtain the fingerprint through a trusted console or provider control plane and compare it with `ssh-keyscan -t ed25519 HOST | ssh-keygen -lf -`. Do not trust an unverified network scan by itself.

## Commands

- `audit`: read-only target and sshd inspection.
- `install-key`: bootstrap the configured public key; native SSH may request the current password.
- `apply`: require key access and install the managed configuration transactionally.
- `verify`: prove new key access, server health, and password-only rejection.
- `harden`: run the complete gated sequence.
- `rollback --backup-id ID`: restore a validated manifest-backed backup.
- `cleanup-backups`: apply the configured retention policy.

Common options are `--env-file PATH`, `--json`, and `--yes`. `--yes` authorizes backup deletion only; it bypasses no security gate. Successful verification reports `KEY_LOGIN=success` and `PASSWORD_AUTH_REJECTED=true` in a sanitized local report.

Backups default to `keep`. `delete-on-success` requires the exact backup ID; `retain-latest` preserves the newest validated backup. See [usage](docs/usage.md) before rollback or deletion.

## Development and license

Run `pwsh -File tests/run-all.ps1 -SkipContainers` or `bash tests/run-all.sh --skip-containers`. Contributions must preserve bilingual parity and contain no credentials or generated reports. Licensed under the [MIT License](LICENSE).
