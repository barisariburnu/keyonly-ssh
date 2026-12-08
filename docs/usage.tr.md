# Kullanım

## Güvenli işlem sırası

Yetkili bir sunucu oturumunu açık tutun. Host parmak izini bağımsız doğrulayın, `.env` oluşturun, `audit` çalıştırın; işletim sistemi, servis, include düzeni ve etkin kimlik doğrulamayı inceleyin. Anahtar kurulu değilse `install-key` çalıştırın; OpenSSH mevcut hesap parolasını ve anahtar parola cümlesini doğrudan isteyebilir. Ardından `harden` çalıştırın, tamamen yeni terminalden normal SSH bağlantısını sınayın ve ancak sonra tutulan oturumu kapatın.

```powershell
.\bin\keyonly-ssh.ps1 audit --env-file .env
.\bin\keyonly-ssh.ps1 install-key --env-file .env
.\bin\keyonly-ssh.ps1 harden --env-file .env
.\bin\keyonly-ssh.ps1 verify --env-file .env --json
```

```bash
./bin/keyonly-ssh.sh audit --env-file .env
./bin/keyonly-ssh.sh install-key --env-file .env
./bin/keyonly-ssh.sh harden --env-file .env
./bin/keyonly-ssh.sh verify --env-file .env --json
```

`apply` ve `harden`, yeni bir anahtar oturumu açılınca ve sunucunun yalnızca `publickey` sunduğu doğrulanınca değişikliği kalıcı yapar. Test başarısız olursa geri alma başlatılır. İstemci erişimi kesilirse sunucudaki zamanlayıcı beş dakika sonra geri almayı dener. `verify` aynı bağlantı testlerini çalıştırır ve ayarı değiştirmeden sunucu ilkesini denetler. Raporlar `KEYONLY_REPORT_DIR` altına yazılır. JSON aynı temizlenmiş özeti taşır.

Geçici politika `/run` altında tutulur. Onaydan önce sunucu yeniden başlatılırsa önceki politika kullanılır. Etkin `Match` blokları veya özel SSH dinleyici başlangıç seçenekleri olan hedefler elle incelenmelidir. SSH ve SCP sabitlenmiş sunucu anahtarını kullanır ve takma adlar ile bağlantı paylaşımı dahil yerel OpenSSH profilini atlar. Doğrudan erişilebilen bir sunucu adı veya IP adresi kullanın.

## Yedek temizleme ve otomasyon

Operasyonel kabul tamamlanana kadar `keep` kullanın. `delete-on-success` durumunda `harden` kesin yedek kimliğini gösterir ve aynı kimliğin yazılmasını ister; `retain-latest` için `DELETE OLD BACKUPS` gerekir. `--yes`, tüm kapılar ve yerel rapor başarılı olduktan sonra yalnız bu silme onayını sağlar. `cleanup-backups` yapılandırılmış politikayı yeniden uygular; `keep` değişiklik yapmaz.

## Geri alma

Mevcut yetkili oturumu açık tutarak çalıştırın:

```powershell
.\bin\keyonly-ssh.ps1 rollback --env-file .env --backup-id 20260831-091638-a1b2c3
```

```bash
./bin/keyonly-ssh.sh rollback --env-file .env --backup-id 20260831-091638-a1b2c3
```

Geri yüklemeden önce manifest, kimlik, özetler, gerçek yol sınırı ve sembolik bağ bulunmaması doğrulanır. Geri alma parola erişimini geri getirebilir; getirdiğini varsaymayın, önce yeni bağlantı sınayın. Şifreli anahtarları otomasyonda platform `ssh-agent` içine yükleyin. Parola veya sudo bilgisini otomatik enjekte etmeyin.
