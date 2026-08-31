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

## Sunucu host parmak izini edinme ve doğrulama

Bu değer kullanıcıya ait `id_ed25519.pub` anahtarının değil, hedef SSH sunucusunun ED25519 host anahtarının parmak izidir. En güvenilir yöntem, sunucunun fiziksel konsolu, hipervizör konsolu veya bulut sağlayıcısının yönetim konsolu üzerinden şu komutu çalıştırmaktır:

```bash
sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256
```

Örnek çıktı:

```text
256 SHA256:IkQdFaywP29Ky/qMCXR2RnUGC6HzGOF0CzogHC/wAlA root@server (ED25519)
```

`.env` dosyasına çıktının yalnızca `SHA256:` ile başlayan bölümünü yazın:

```dotenv
KEYONLY_HOST_KEY_FINGERPRINT=SHA256:IkQdFaywP29Ky/qMCXR2RnUGC6HzGOF0CzogHC/wAlA
```

Sunucunun kimliğini daha önce güvenilir biçimde doğruladıysanız aynı komutu mevcut SSH oturumu üzerinden de çalıştırabilirsiniz:

```powershell
$keyPath = Join-Path $env:USERPROFILE '.ssh\id_ed25519'
ssh -tt -i $keyPath USER@HOST `
  "sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256"
```

```bash
ssh -tt -i ~/.ssh/id_ed25519 USER@HOST \
  'sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256'
```

`-tt`, uzak `sudo` komutunun parolayı doğrudan terminalden okuyabilmesi için pseudo-terminal ayırır. İstendiğinde önce özel anahtarın parola cümlesini, ardından ayrı olarak sudo parolasını girin; yazarken karakter görünmemesi normaldir.

İstemcinin ağ üzerinden gördüğü anahtarı ayrıca görüntüleyin:

```powershell
ssh-keyscan -p 22 -t ed25519 HOST 2>$null | ssh-keygen -lf - -E sha256
```

```bash
ssh-keyscan -p 22 -t ed25519 HOST 2>/dev/null | ssh-keygen -lf - -E sha256
```

Konsoldan alınan değer ile istemcinin gördüğü değer birebir aynı olmalıdır. `ssh-keyscan` yalnızca ağın sunduğu anahtarı gösterir; tek başına sunucunun kimliğini kanıtlamaz ve olası aradaki-adam saldırısını tespit edemez. `ssh-keygen -lf ~/.ssh/id_ed25519.pub` ise kullanıcı anahtarınızın parmak izini verir ve bu alanda kullanılmamalıdır.

Göreli anahtar yolları `.env` dizinine göre çözülür. Boşluk içeren yolları tek veya çift tırnakla yazın; tırnaklar değişmez biçimde kaldırılır. Taşınabilir Windows örneklerinde ileri eğik çizgi kullanın. `.env.example` dışında `.env` ve `.env.*` Git tarafından yok sayılır.

Host parmak izi bağımsız ve güvenilir bir kanaldan gelmelidir. Aynı güvensiz bağlantı üzerinden alınan değer kimliği kanıtlamaz. Şifreli özel anahtarlar desteklenir; parola cümlesini `ssh-agent` veya yerel OpenSSH istemi yönetmelidir.
