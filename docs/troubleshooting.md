# Troubleshooting

Host mismatch (`30`) means stop: compare the configured fingerprint through a trusted console. Key failure (`40`) usually means wrong key, agent state, ownership/mode, username, or server policy. On Windows use the built-in OpenSSH consistently and restrict private-key ACLs; Git Bash path syntax differs. On CachyOS install `openssh`; `ssh-copy-id` is optional. An invisible sudo prompt is normal; type the password and press Enter.

Shell startup errors such as a missing `.cargo/env` should be fixed in the account startup file because they can pollute machine-readable output. Ubuntu normally uses `ssh.service`; Rocky uses `sshd.service`. Exit `60` commonly means the expected global drop-in include is missing/late; the tool deliberately will not edit the main config. Check SELinux labels with `restorecon -R ~/.ssh` when login fails despite correct modes. Preserve the active session if rollback fails.

The OpenSSH post-quantum warning is not an authentication failure; upgrade client/server deliberately after compatibility testing. A locked private key needs `ssh-agent` or an interactive passphrase. No password is read from `.env`.

| Code | Meaning / first action |
|---:|---|
| `10` | Invalid configuration or CLI; compare `.env.example`. |
| `20` | Missing command/key/file; install prerequisites and verify paths. |
| `30` | Host fingerprint mismatch; stop and verify out of band. |
| `40` | Key authentication not proven; inspect key, agent, account, modes. |
| `50` | Sudo/privilege failure; retain session and verify sudo. |
| `60` | Unsupported target/include/config; do not force apply. |
| `70` | Syntax, reload, or service health failure; inspect rollback result. |
| `80` | New post-change key login failed; keep current session open. |
| `81` | Password rejection was not conclusive; treat hardening as failed. |
| `90` | Backup/rollback safety failure; do not delete anything manually. |
