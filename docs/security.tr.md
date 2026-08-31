# Güvenlik modeli

KeyOnly SSH; yanlışlıkla erişim kaybı, güvensiz ağda host taklidi, tehlikeli yapılandırma önceliği, dotenv komut enjeksiyonu ve geniş kapsamlı yedek silmeye karşı koruma sağlar. Ele geçirilmiş istemciyi, root erişimi kaybedilmiş sunucuyu, kilidi açık çalınmış özel anahtarı, kötü niyetli SSH uygulamasını veya tüm kurtarma kanallarının kaybını çözmez.

Kimlik doğrulamadan önce host kimliği sabitlenir. Özel anahtar yapılandırılmış yolundan çıkmaz; açık anahtar yüklemeleri geçici, sahipliği denetlenmiş, tek kayıtlı dosyalardır. Parola, sudo istemi ve parola cümlesi yerel OpenSSH/sudo içinde kalır. Dotenv ayrıştırıcısı değerlendirme sözdizimini ve gizli alanları reddeder.

Hedef denetimi Ubuntu/Rocky, systemd, geçerli sözdizimi ve erken include düzenini zorunlu kılar. Anahtar kurulumu hedef kullanıcı olarak çalışır ve sembolik bağ etkisini sınırlar. Yetkili apply yalnız sshd yapılandırmasını—host anahtarlarını veya `authorized_keys` dosyasını değil—gerçek yolu doğrulanmış, kip 700 bir `/root` altına yedekler. Sabit `00-keyonly-ssh.conf` atomik kurulur, `sshd -t`/`sshd -T` ile doğrulanır ve restart yerine reload yapılır. Hata önceki yönetilen dosyayı geri getirir.

Değişiklik sonrası başarı, yeni anahtar süreci ve açık anahtarı kapalı istemcide yalnız `publickey` yönteminin sunulduğu kanıtını ister. Raporlar parmak izi ve operasyonel metadata içerir; anahtar, kimlik bilgisi, ortam metni, rastgele config veya ayrıntılı SSH izi içermez.

Yedekler SSH politikasını, direktiflerdeki kullanıcıları ve ağ düzenini gösterebilir; hassas root verisi sayın. Silme; geçerli kimlik, manifest/özet, gerçek yol sınırı, sembolik bağ bulunmaması, tamamlanmış doğrulama/rapor ve açık onay ister. Kabul bitene kadar `keep` kullanın, sonra politikaya göre silin. Bant dışı konsol ve istemci özel anahtarının şifreli çevrimdışı kopyasını koruyun.
