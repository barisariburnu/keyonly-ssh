# Security model

KeyOnly SSH protects against accidental lockout, host impersonation on an untrusted network, unsafe configuration precedence, dotenv command injection, and broad backup deletion. It does not protect a compromised client, root-compromised server, stolen unlocked private key, malicious SSH implementation, or loss of every recovery channel.

SSH and SCP use the verified ED25519 host key from an isolated `known_hosts` file. The client disables session sharing and other host key trust sources. Public-key uploads are temporary, owner-checked, single-record files. The installer preserves options on an already authorized key. Passwords, sudo prompts, and passphrases stay inside native OpenSSH and sudo.

The target audit requires Ubuntu or Rocky, systemd, valid syntax, and a supported early include. A configuration that contains a `Match` block requires manual review. Privileged helpers run from an inline payload in a root shell with a clean environment. Apply snapshots sshd configuration under a canonical mode-700 `/root` child and arms a systemd timer before installing the drop-in. The previous settings are restored on a failed live check, including when the client loses access and the timer performs recovery.

Post-change success requires a new key process and a public-key-disabled probe whose offered methods are only `publickey`. Reports contain fingerprints and operational metadata, not keys, credentials, environment text, arbitrary config, or verbose SSH traces.

Backups can reveal SSH policy, usernames in directives, and network layout; treat them as sensitive root data. Deletion requires a valid ID, manifest and hashes, canonical containment, no symlinks, completed verification/reporting, and explicit confirmation. Prefer `keep` through acceptance, then delete according to policy. Preserve an out-of-band console and an encrypted offline copy of the client private key.
