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

## Obtaining and verifying the server host fingerprint

This value is the fingerprint of the target SSH server's ED25519 host key, not the user's `id_ed25519.pub` key. The most trustworthy method is to run the following command through the server's physical console, hypervisor console, or cloud provider management console:

```bash
sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256
```

Example output:

```text
256 SHA256:IkQdFaywP29Ky/qMCXR2RnUGC6HzGOF0CzogHC/wAlA root@server (ED25519)
```

Copy only the section beginning with `SHA256:` into `.env`:

```dotenv
KEYONLY_HOST_KEY_FINGERPRINT=SHA256:IkQdFaywP29Ky/qMCXR2RnUGC6HzGOF0CzogHC/wAlA
```

If the server identity has already been established through a trusted method, you may run the same command through an existing SSH session:

```powershell
$keyPath = Join-Path $env:USERPROFILE '.ssh\id_ed25519'
ssh -tt -i $keyPath USER@HOST `
  "sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256"
```

```bash
ssh -tt -i ~/.ssh/id_ed25519 USER@HOST \
  'sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256'
```

`-tt` allocates a pseudo-terminal so that remote `sudo` can read its password directly from the terminal. Enter the private-key passphrase first when requested, followed separately by the sudo password; no characters being displayed while typing is normal.

Also display the key observed by the client over the network:

```powershell
ssh-keyscan -p 22 -t ed25519 HOST 2>$null | ssh-keygen -lf - -E sha256
```

```bash
ssh-keyscan -p 22 -t ed25519 HOST 2>/dev/null | ssh-keygen -lf - -E sha256
```

The console value and the client-observed value must match exactly. `ssh-keyscan` only displays the key presented over the network; by itself it does not prove server identity or detect a man-in-the-middle attack. `ssh-keygen -lf ~/.ssh/id_ed25519.pub` prints the user's key fingerprint and must not be used for this field.

Relative key paths resolve from the `.env` directory. Quote paths containing spaces with single or double quotes; quotes are removed literally. Use forward slashes in portable Windows examples. `.env` and `.env.*` are ignored by Git, except `.env.example`.

The host fingerprint must come from an independent trusted channel. A value collected over the same untrusted connection does not establish identity. Encrypted private keys are supported; let `ssh-agent` or the native OpenSSH prompt handle the passphrase.
