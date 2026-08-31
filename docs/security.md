# Security model

KeyOnly SSH protects against accidental lockout, host impersonation on an untrusted network, unsafe configuration precedence, dotenv command injection, and broad backup deletion. It does not protect a compromised client, root-compromised server, stolen unlocked private key, malicious SSH implementation, or loss of every recovery channel.

Host identity is pinned before authentication. The private key never leaves its configured path; public-key uploads are temporary, owner-checked, single-record files. Passwords, sudo prompts, and passphrases stay inside native OpenSSH/sudo. The dotenv parser rejects evaluation syntax and secret fields.

The target audit requires Ubuntu/Rocky, systemd, valid syntax, and a supported early include. Key installation runs as the target user, limiting symlink impact. Privileged apply backs up only sshd configuration—never host keys or `authorized_keys`—under a canonical mode-700 `/root` child. A fixed `00-keyonly-ssh.conf` is atomically installed, validated with `sshd -t`/`sshd -T`, and followed by reload, not restart. Failure restores the prior managed file.

Post-change success requires a new key process and a public-key-disabled probe whose offered methods are only `publickey`. Reports contain fingerprints and operational metadata, not keys, credentials, environment text, arbitrary config, or verbose SSH traces.

Backups can reveal SSH policy, usernames in directives, and network layout; treat them as sensitive root data. Deletion requires a valid ID, manifest and hashes, canonical containment, no symlinks, completed verification/reporting, and explicit confirmation. Prefer `keep` through acceptance, then delete according to policy. Preserve an out-of-band console and an encrypted offline copy of the client private key.
