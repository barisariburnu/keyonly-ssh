# Configuration

Copy `.env.example` to `.env`. The parser reads literal `KEY=VALUE` records; it never sources or evaluates the file. Unknown, duplicate, multiline, command-substitution, and secret-like fields are rejected. Never add passwords, sudo credentials, passphrases, or key contents.

| Key | Required / default | Validation and purpose |
|---|---|---|
| `KEYONLY_HOST` | required | DNS name, IPv4, or IPv6 literal; no scheme or whitespace. |
| `KEYONLY_PORT` | `22` | Integer 1–65535. |
| `KEYONLY_USER` | required | Linux account matching the portable username pattern. |
| `KEYONLY_PRIVATE_KEY_PATH` | required | Existing local private-key path; never copied or reported. Windows example: `C:/Users/me/.ssh/id_ed25519`; Unix: `~/.ssh/id_ed25519`. |
| `KEYONLY_PUBLIC_KEY_PATH` | required | Existing matching `.pub` file. Only its fingerprint is reported. |
| `KEYONLY_HOST_KEY_FINGERPRINT` | required | Exact trusted `SHA256:` ED25519 host fingerprint. |
| `KEYONLY_TARGET_OS` | `auto` | `auto`, `ubuntu`, or `rocky`; discovery remains mandatory. |
| `KEYONLY_SERVICE_NAME` | `auto` | `auto`, `ssh`, or `sshd`; unsafe names are rejected. |
| `KEYONLY_BACKUP_ROOT` | `/root/keyonly-ssh-backups` | Absolute constrained child of `/root`; never `/root` itself. |
| `KEYONLY_BACKUP_POLICY` | `keep` | `keep`, `delete-on-success`, or `retain-latest`. |
| `KEYONLY_REQUIRE_PUBLICKEY_ONLY` | `true` | Strict boolean; v0.1 requires `true` for hardening. |
| `KEYONLY_DISABLE_PASSWORD_AUTH` | `true` | Strict boolean; v0.1 requires `true`. |
| `KEYONLY_DISABLE_KBD_INTERACTIVE` | `true` | Strict boolean; v0.1 requires `true`. |
| `KEYONLY_REPORT_DIR` | `.keyonly-ssh/reports` | Local sanitized report/runtime directory. |
| `KEYONLY_CONNECT_TIMEOUT_SECONDS` | `10` | Integer 1–120. |

Relative key paths resolve from the `.env` directory. Quote paths containing spaces with single or double quotes; quotes are removed literally. Use forward slashes in portable Windows examples. `.env` and `.env.*` are ignored by Git, except `.env.example`.

The host fingerprint must come from an independent trusted channel. A value collected over the same untrusted connection does not establish identity. Encrypted private keys are supported; let `ssh-agent` or the native OpenSSH prompt handle the passphrase.
