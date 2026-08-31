# Sorun giderme

Host uyuşmazlığı (`30`) durmanız gerektiğini söyler: yapılandırılmış parmak izini güvenilir konsoldan karşılaştırın. Anahtar hatası (`40`) genellikle yanlış anahtar, agent durumu, sahiplik/kip, kullanıcı veya sunucu politikasıdır. Windows'ta yerleşik OpenSSH'yi tutarlı kullanın ve özel anahtar ACL'sini kısıtlayın; Git Bash yol biçimi farklıdır. CachyOS'ta `openssh` kurun; `ssh-copy-id` zorunlu değildir. Görünmeyen sudo istemi normaldir; parolayı yazıp Enter'a basın.

Eksik `.cargo/env` gibi shell başlangıç hatalarını hesap profilinde düzeltin; makine çıktısını kirletebilir. Ubuntu genellikle `ssh.service`, Rocky `sshd.service` kullanır. `60`, beklenen global drop-in include satırının eksik/geç olduğunu gösterir; araç ana config'i bilerek değiştirmez. Kipler doğruyken giriş başarısızsa SELinux için `restorecon -R ~/.ssh` kontrol edin. Geri alma başarısızsa etkin oturumu koruyun.

OpenSSH post-quantum uyarısı kimlik doğrulama hatası değildir; uyumluluk testinden sonra istemci/sunucuyu planlı yükseltin. Kilitli özel anahtar `ssh-agent` veya etkileşimli parola cümlesi ister. `.env` içinden parola okunmaz.

| Kod | Anlam / ilk işlem |
|---:|---|
| `10` | Geçersiz config/CLI; `.env.example` ile karşılaştırın. |
| `20` | Eksik komut/anahtar/dosya; gereksinimleri ve yolları denetleyin. |
| `30` | Host parmak izi uyuşmaz; durun, bant dışı doğrulayın. |
| `40` | Anahtar erişimi kanıtlanmadı; anahtar, agent, hesap ve kipleri inceleyin. |
| `50` | Sudo/yetki hatası; oturumu tutun ve sudo'yu doğrulayın. |
| `60` | Desteklenmeyen hedef/include/config; apply zorlamayın. |
| `70` | Sözdizimi, reload veya servis sağlığı hatası; geri alma sonucuna bakın. |
| `80` | Değişiklik sonrası yeni anahtar girişi başarısız; mevcut oturumu kapatmayın. |
| `81` | Parola reddi kesin kanıtlanmadı; hardening başarısız sayılır. |
| `90` | Yedek/geri alma güvenlik hatası; elle silme yapmayın. |
