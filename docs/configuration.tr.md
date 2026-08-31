# Yapılandırma

`.env.example` dosyasını `.env` olarak kopyalayın. Ayrıştırıcı yalnızca değişmez `KEY=VALUE` kayıtlarını okur; dosyayı hiçbir zaman source/eval etmez. Bilinmeyen, yinelenen, çok satırlı, komut çalıştıran ve gizli bilgi çağrıştıran alanlar reddedilir. Parola, sudo bilgisi, parola cümlesi veya anahtar içeriği eklemeyin.

| Anahtar | Zorunlu / varsayılan | Doğrulama ve amaç |
|---|---|---|
| `KEYONLY_HOST` | zorunlu | DNS adı, IPv4 veya IPv6; şema ve boşluk kabul edilmez. |
| `KEYONLY_PORT` | `22` | 1–65535 arasında tamsayı. |
| `KEYONLY_USER` | zorunlu | Taşınabilir Linux kullanıcı adı kalıbı. |
| `KEYONLY_PRIVATE_KEY_PATH` | zorunlu | Var olan yerel özel anahtar; kopyalanmaz ve raporlanmaz. Windows: `C:/Users/me/.ssh/id_ed25519`; Unix: `~/.ssh/id_ed25519`. |
| `KEYONLY_PUBLIC_KEY_PATH` | zorunlu | Eşleşen mevcut `.pub` dosyası; yalnız parmak izi raporlanır. |
| `KEYONLY_HOST_KEY_FINGERPRINT` | zorunlu | Güvenilir kaynaktan alınmış kesin `SHA256:` ED25519 host parmak izi. |
| `KEYONLY_TARGET_OS` | `auto` | `auto`, `ubuntu` veya `rocky`; keşif yine zorunludur. |
| `KEYONLY_SERVICE_NAME` | `auto` | `auto`, `ssh` veya `sshd`; güvensiz adlar reddedilir. |
| `KEYONLY_BACKUP_ROOT` | `/root/keyonly-ssh-backups` | `/root` altında kısıtlı mutlak alt yol; `/root` olamaz. |
| `KEYONLY_BACKUP_POLICY` | `keep` | `keep`, `delete-on-success` veya `retain-latest`. |
| `KEYONLY_REQUIRE_PUBLICKEY_ONLY` | `true` | Katı boolean; v0.1 hardening için `true` ister. |
| `KEYONLY_DISABLE_PASSWORD_AUTH` | `true` | Katı boolean; v0.1 `true` ister. |
| `KEYONLY_DISABLE_KBD_INTERACTIVE` | `true` | Katı boolean; v0.1 `true` ister. |
| `KEYONLY_REPORT_DIR` | `.keyonly-ssh/reports` | Yerel, temizlenmiş rapor/çalışma dizini. |
| `KEYONLY_CONNECT_TIMEOUT_SECONDS` | `10` | 1–120 arasında tamsayı. |

Göreli anahtar yolları `.env` dizinine göre çözülür. Boşluk içeren yolları tek veya çift tırnakla yazın; tırnaklar değişmez biçimde kaldırılır. Taşınabilir Windows örneklerinde ileri eğik çizgi kullanın. `.env.example` dışında `.env` ve `.env.*` Git tarafından yok sayılır.

Host parmak izi bağımsız ve güvenilir bir kanaldan gelmelidir. Aynı güvensiz bağlantı üzerinden alınan değer kimliği kanıtlamaz. Şifreli özel anahtarlar desteklenir; parola cümlesini `ssh-agent` veya yerel OpenSSH istemi yönetmelidir.
