# KeyOnly SSH

KeyOnly SSH, desteklenen Ubuntu ve Rocky Linux OpenSSH sunucularını güvenli biçimde yalnızca açık anahtarla kimlik doğrulamaya geçirir. Eşdeğer PowerShell ve Bash istemcileri host parmak izini doğrular, yeni anahtar oturumunu kanıtlar, root erişimli yedek oluşturur, atomik drop-in uygular, SSH'yi yeniden yükler ve yalnızca parola ile girişin reddedildiğini kanıtlar.

> `harden` ve ayrı bir elle bağlantı başarıyla bitene kadar mevcut yetkili oturumu açık tutun. Yanlış anahtar veya parmak izi erişimi kesebilir.

[English](README.md) · [Yapılandırma](docs/configuration.tr.md) · [Kullanım](docs/usage.tr.md) · [Güvenlik](docs/security.tr.md) · [Sorun giderme](docs/troubleshooting.tr.md)

## Destek matrisi

| Rol | Desteklenen sistemler |
|---|---|
| İstemci | Windows PowerShell 5.1/7; Bash 4.4+ ile CachyOS, Ubuntu, Rocky |
| Hedef | systemd ve OpenSSH kullanan Ubuntu veya Rocky Linux |

Gereksinimler: OpenSSH `ssh`, `scp`, `ssh-keyscan`, `ssh-keygen`; Bash veya PowerShell; güvenilir kaynaktan doğrulanmış ED25519 host parmak izi; mevcut SSH anahtar çifti ve hedefte sudo. Parola, sudo parolası ve anahtar parola cümlesi yalnızca yerel araçların istemlerinde girilir.

## Beş dakikalık başlangıç

```powershell
Copy-Item .env.example .env
# Yalnızca gizli olmayan değerleri düzenleyin:
.\bin\keyonly-ssh.ps1 audit --env-file .env
.\bin\keyonly-ssh.ps1 harden --env-file .env
```

```bash
cp .env.example .env
# Yalnızca gizli olmayan değerleri düzenleyin:
./bin/keyonly-ssh.sh audit --env-file .env
./bin/keyonly-ssh.sh harden --env-file .env
```

Parmak izini güvenilir konsol veya sağlayıcı kontrol panelinden alın; `ssh-keyscan -t ed25519 HOST | ssh-keygen -lf -` sonucu ile karşılaştırın. Ağ taramasına tek başına güvenmeyin.

## Komutlar

- `audit`: salt okunur hedef ve sshd denetimi.
- `install-key`: yapılandırılmış açık anahtarı kurar; yerel SSH mevcut parolayı isteyebilir.
- `apply`: anahtar erişimini zorunlu kılar ve yönetilen yapılandırmayı işlemsel uygular.
- `verify`: yeni anahtar erişimini, servis sağlığını ve parola reddini kanıtlar.
- `harden`: tüm güvenlik kapılarını sırasıyla çalıştırır.
- `rollback --backup-id ID`: manifest ile doğrulanmış yedeği geri yükler.
- `cleanup-backups`: yapılandırılmış saklama politikasını uygular.

Ortak seçenekler `--env-file PATH`, `--json` ve `--yes` seçenekleridir. `--yes` yalnızca yedek silmeyi yetkilendirir; hiçbir güvenlik kapısını atlamaz. Başarılı doğrulama, temizlenmiş yerel raporda `KEY_LOGIN=success` ve `PASSWORD_AUTH_REJECTED=true` üretir.

Varsayılan politika `keep` değeridir. `delete-on-success` kesin yedek kimliğini ister; `retain-latest` en yeni doğrulanmış yedeği korur. Geri alma veya silmeden önce [kullanım kılavuzunu](docs/usage.tr.md) okuyun.

## Geliştirme ve lisans

`pwsh -File tests/run-all.ps1 -SkipContainers` veya `bash tests/run-all.sh --skip-containers` çalıştırın. Katkılar iki dilde eşdeğer olmalı; kimlik bilgisi veya üretilmiş rapor içermemelidir. [MIT Lisansı](LICENSE) ile lisanslanmıştır.
